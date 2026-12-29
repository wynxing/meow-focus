package companionfixture

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"time"
)

// Managed children each have a private stdin pipe: EOF is a lifecycle signal
// for both test server and GUI. A timeout is followed by killing only that
// exact child, never unrelated processes.
type Child struct {
	cmd     *exec.Cmd
	in      io.WriteCloser
	Done    chan struct{}
	waitErr error
}

func (c *Child) wait() {
	c.waitErr = c.cmd.Wait()
	close(c.Done)
}
func (c *Child) Stop() {
	if c == nil {
		return
	}
	_ = c.in.Close()
	select {
	case <-c.Done:
	case <-time.After(4 * time.Second):
		_ = c.cmd.Process.Kill()
		<-c.Done
	}
}
func (c *Child) Err() error {
	<-c.Done
	return c.waitErr
}

// Server and GUI paths are selected by the launcher from its own extraction
// directory, never from a network response or shell command. The readiness
// protocol is bounded and passed through anonymous pipes, not files/argv.
func StartServer(ctx context.Context, path string) (*Child, Ready, error) {
	cmd := exec.CommandContext(ctx, path)
	cmd.Dir = filepath.Dir(path)
	// Child processes do not need the user's environment, proxy credentials,
	// PATH, or account tokens. Windows needs only its system root.
	cmd.Env = []string{}
	if root := os.Getenv("SystemRoot"); root != "" {
		cmd.Env = append(cmd.Env, "SystemRoot="+root)
	}
	in, err := cmd.StdinPipe()
	if err != nil {
		return nil, Ready{}, err
	}
	out, err := cmd.StdoutPipe()
	if err != nil {
		in.Close()
		return nil, Ready{}, err
	}
	cmd.Stderr = io.Discard
	if err = cmd.Start(); err != nil {
		in.Close()
		out.Close()
		return nil, Ready{}, err
	}
	c := &Child{cmd: cmd, in: in, Done: make(chan struct{})}
	go c.wait()
	type reply struct {
		ready Ready
		err   error
	}
	result := make(chan reply, 1)
	go func() {
		reader := bufio.NewReaderSize(out, MaxLine)
		line, err := ReadLine(reader)
		if err != nil {
			result <- reply{err: ErrInvalid}
			return
		}
		v, err := ParseReady(line)
		result <- reply{ready: v, err: err}
		// The server emits a single readiness message. Always drain anything
		// subsequent without printing or storing it.
		_, _ = io.Copy(io.Discard, reader)
	}()
	select {
	case result := <-result:
		if result.err != nil {
			c.Stop()
			return nil, Ready{}, result.err
		}
		return c, result.ready, nil
	case <-ctx.Done():
		c.Stop()
		return nil, Ready{}, ctx.Err()
	case <-time.After(12 * time.Second):
		c.Stop()
		return nil, Ready{}, errors.New("隔离服务未就绪")
	}
}
func StartPet(ctx context.Context, path string, offer Offer) (*Child, error) {
	// Validate independently before passing an offer to the GUI.
	if _, err := offer.transport(); err != nil {
		return nil, err
	}
	cmd := exec.CommandContext(ctx, path)
	cmd.Dir = filepath.Dir(path)
	// Child processes do not need the user's environment, proxy credentials,
	// PATH, or account tokens. Windows needs only its system root.
	cmd.Env = []string{}
	if root := os.Getenv("SystemRoot"); root != "" {
		cmd.Env = append(cmd.Env, "SystemRoot="+root)
	}
	in, err := cmd.StdinPipe()
	if err != nil {
		return nil, err
	}
	cmd.Stdout = io.Discard
	cmd.Stderr = io.Discard
	if err = cmd.Start(); err != nil {
		in.Close()
		return nil, err
	}
	c := &Child{cmd: cmd, in: in, Done: make(chan struct{})}
	go c.wait()
	if err = json.NewEncoder(in).Encode(offer); err != nil {
		c.Stop()
		return nil, err
	}
	return c, nil
}

// Simulated phone control is part of the fixture ONLY; the normal desktop
// application never imports these mutation routes. State is entirely local
// and fictional. The phone bearer is only held in launcher memory.
type Phone struct {
	base             string
	serverID         string
	client           *http.Client
	a, b             string
	ownID, partnerID int64
	requestSeq       int64
}

func NewPhone(ready Ready) (*Phone, error) {
	if !validToken(ready.PhoneA) || !validToken(ready.PhoneB) || ready.PhoneA == ready.PhoneB {
		return nil, ErrInvalid
	}
	client, err := ready.Offer.Client()
	if err != nil {
		return nil, err
	}
	return &Phone{base: ready.URL, serverID: ready.ServerID, client: client, a: ready.PhoneA, b: ready.PhoneB}, nil
}
func (p *Phone) post(ctx context.Context, route, token string, body any, want int) ([]byte, error) {
	raw, err := json.Marshal(body)
	if err != nil {
		return nil, ErrInvalid
	}
	defer clear(raw)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, p.base+route, bytes.NewReader(raw))
	if err != nil {
		return nil, ErrInvalid
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json")
	req.Header.Set("Authorization", "Bearer "+token)
	resp, err := p.client.Do(req)
	if err != nil {
		return nil, errors.New("隔离服务不可用，请重启验收工具")
	}
	defer resp.Body.Close()
	if resp.TLS == nil || len(resp.TLS.VerifiedChains) == 0 || resp.Header.Get("X-MeowFocus-Server-ID") != p.serverID || resp.Header.Get("Cache-Control") != "no-store" {
		return nil, ErrInvalid
	}
	if resp.StatusCode != want {
		if resp.StatusCode == 401 {
			return nil, errors.New("虚构会话已过期，请重启验收工具")
		}
		return nil, fmt.Errorf("隔离操作未完成（HTTP %d）；请勿重复提交未知操作", resp.StatusCode)
	}
	r, err := io.ReadAll(io.LimitReader(resp.Body, MaxLine+1))
	if err != nil || len(r) > MaxLine {
		return nil, ErrInvalid
	}
	return r, nil
}
func (p *Phone) start(ctx context.Context, own bool) error {
	id, token, minutes := &p.partnerID, p.b, 40
	if own {
		id, token, minutes = &p.ownID, p.a, 25
	}
	if *id != 0 {
		return errors.New("已有虚构专注；请先取消")
	}
	p.requestSeq++
	key := "fixture-ui-focus-" + strconv.FormatInt(p.requestSeq, 10)
	raw, err := p.post(ctx, "/api/v1/focus/start-recoverable", token,
		map[string]any{"tag": "隔离验收", "mode": "countdown", "target_minutes": minutes, "request_id": key}, 201)
	if err != nil {
		return err
	}
	var r struct {
		Session struct{ ID int64 } `json:"session"`
	}
	if json.Unmarshal(raw, &r) != nil || r.Session.ID <= 0 {
		return ErrInvalid
	}
	*id = r.Session.ID
	return nil
}
func (p *Phone) abort(ctx context.Context, own bool) error {
	id, token := &p.partnerID, p.b
	if own {
		id, token = &p.ownID, p.a
	}
	if *id == 0 {
		return errors.New("尚未启动这位虚构用户的专注")
	}
	_, err := p.post(ctx, "/api/v1/focus/abort", token, map[string]any{"session_id": *id}, 200)
	if err == nil {
		*id = 0
	}
	return err
}
func (p *Phone) Action(ctx context.Context, command string) (string, error) {
	var err error
	note := ""
	switch command {
	case "1":
		err = p.start(ctx, true)
		note = "本人手机已启动虚构 25 分钟专注；桌宠下次同步进入专注姿势。"
	case "2":
		err = p.abort(ctx, true)
		note = "本人虚构专注已取消；桌宠下次同步不再显示该计时。"
	case "3":
		err = p.start(ctx, false)
		note = "搭档手机已开始虚构 40 分钟专注；不应显示为本人的计时。"
	case "4":
		err = p.abort(ctx, false)
		note = "搭档虚构专注已取消。"
	case "5":
		_, err = p.post(ctx, "/api/v1/couples/unbind", p.b, map[string]any{"immediate": false}, 200)
		note = "虚构小屋进入冷静期；桌宠应清除可信状态，回到隔离演示。"
	case "6":
		_, err = p.post(ctx, "/api/v1/couples/unbind/cancel", p.b, map[string]any{}, 200)
		note = "虚构小屋恢复；桌宠可重新取得可信状态。"
	default:
		return "", errors.New("未知命令")
	}
	if err != nil {
		return "", err
	}
	return note, nil
}

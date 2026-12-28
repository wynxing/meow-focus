//go:build windows && amd64 && companion_ui_fixture

package main

import (
	"bufio"
	"context"
	"io"
	"os"

	"github.com/wynxing/meow-focus/desktop/internal/companionfixture"
)

var isolatedOffer companionfixture.Offer
var launcherPipe *bufio.Reader

// This separate binary can start only with an inherited, bounded offer. It
// never trusts arbitrary public servers or accepts a CA path/address from UI.
func initTestUI() error {
	launcherPipe = bufio.NewReaderSize(os.Stdin, companionfixture.MaxLine)
	line, err := companionfixture.ReadLine(launcherPipe)
	if err != nil {
		return err
	}
	isolatedOffer, err = companionfixture.ParseOffer(line)
	return err
}
func modeTitle(s string) string  { return "隔离验收 · " + s }
func modeStatus(s string) string { return "隔离测试 · " + s }
func allowServerEdit() bool      { return false }
func prepareTestLogin(d *loginDialog) {
	textFor(d.server, isolatedOffer.URL)
	textFor(d.name, companionfixture.LoginA)
	restoreTestPassword(d)
	// EM_SETREADONLY: only the fake fixture identity can ever be submitted.
	for _, h := range []uintptr{d.server, d.name, d.password} {
		sendMessage.Call(h, 0x00CF, 1, 0)
	}
	setEnabled(d.server, false)
	textFor(d.status, "本机隔离虚构账户。先检查服务器，不需要真实密码。")
}
func restoreTestPassword(d *loginDialog) {
	textFor(d.password, companionfixture.Password)
}
func allowLoginInput(name string, password []byte) bool {
	return name == companionfixture.LoginA && string(password) == companionfixture.Password
}
func probeUI(ctx context.Context, raw string) (*companionEndpoint, error) {
	if raw != isolatedOffer.URL {
		return nil, companionfixture.ErrInvalid
	}
	client, err := isolatedOffer.Client()
	if err != nil {
		return nil, err
	}
	return probeCompanionWithHTTP(ctx, raw, isolatedOffer.ServerID, client)
}
func startTestUI(s *shell) {
	hwnd := s.hwnd
	go func() {
		// The launcher owns this pipe. Parent exit/console close makes the GUI
		// terminate without background services or spare credentials.
		_, _ = io.Copy(io.Discard, launcherPipe)
		postMessage.Call(hwnd, wmClose, 0, 0)
	}()
	s.showLogin()
}

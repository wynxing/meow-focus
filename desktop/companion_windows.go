//go:build windows && amd64

package main

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

var (
	getWindowTextLength = user32.NewProc("GetWindowTextLengthW")
	getWindowText       = user32.NewProc("GetWindowTextW")
	setWindowText       = user32.NewProc("SetWindowTextW")
	enableWindow        = user32.NewProc("EnableWindow")
	setFocus            = user32.NewProc("SetFocus")
	sendMessage         = user32.NewProc("SendMessageW")
	isDialogMessage     = user32.NewProc("IsDialogMessageW")
	getDpiForSystem     = user32.NewProc("GetDpiForSystem")
	getStockObject      = gdi32.NewProc("GetStockObject")
)

const (
	wmCommand      = 0x0111
	wmAuthResult   = 0x8002
	wmPollResult   = 0x8003
	wmLogoutResult = 0x8004
	idConnect      = 107
	idDisconnect   = 108
	idProbe        = 500
	idLogin        = 501
	idCancelLogin  = 502
	idServerEdit   = 503
	enChange       = 0x0300
	wsChild        = 0x40000000
	wsVisible      = 0x10000000
	wsTabStop      = 0x00010000
	wsBorder       = 0x00800000
	esPassword     = 0x20
	esAutoHScroll  = 0x80
)

type loginResult struct {
	serial     uint64
	endpoint   *companionEndpoint
	connection *companionConnection
	err        error
	login      bool
}
type nativePollResult struct {
	epoch uint64
	err   error
}
type loginDialog struct {
	owner                                                        *shell
	hwnd, server, name, password, probe, login, status, identity uintptr
	serial                                                       uint64
	cancel                                                       context.CancelFunc
	endpoint                                                     *companionEndpoint
	probedRaw                                                    string
	busy                                                         bool
}

var registeredLoginClass bool

func uiScale(v int32) int32 {
	dpi := uintptr(96)
	if getDpiForSystem.Find() == nil {
		if d, _, _ := getDpiForSystem.Call(); d >= 96 && d <= 384 {
			dpi = d
		}
	}
	return int32(int64(v) * int64(dpi) / 96)
}
func textFor(hwnd uintptr, s string) {
	setWindowText.Call(hwnd, uintptr(unsafe.Pointer(wide(s))))
}
func setEnabled(hwnd uintptr, v bool) {
	var b uintptr
	if v {
		b = 1
	}
	enableWindow.Call(hwnd, b)
}
func readEdit(hwnd uintptr, max int) string {
	n, _, _ := getWindowTextLength.Call(hwnd)
	if n == 0 || n > uintptr(max) {
		return ""
	}
	b := make([]uint16, int(n)+1)
	getWindowText.Call(hwnd, uintptr(unsafe.Pointer(&b[0])), uintptr(len(b)))
	s := utf16String(b)
	clear(b)
	return s
}
func utf16String(b []uint16) string {
	// syscall.UTF16ToString also removes the terminal NUL.
	return syscall.UTF16ToString(b)
}

func (s *shell) showLogin() {
	if s.loginDialog != nil {
		setForegroundWindow.Call(s.loginDialog.hwnd)
		return
	}
	if s.connection != nil {
		return
	}
	if s.hidden {
		s.setHidden(false)
	}
	if s.authResults == nil {
		s.authResults = make(chan loginResult, 4)
	}
	s.authSerial++
	d := &loginDialog{owner: s, serial: s.authSerial}
	s.loginDialog = d
	instance, _, _ := getModuleHandle.Call(0)
	className := wide("MeowFocusSecureLogin")
	if !registeredLoginClass {
		cl := wndClass{size: uint32(unsafe.Sizeof(wndClass{})), wndProc: syscall.NewCallback(loginWindowProc), instance: instance, brush: 6, className: className}
		if r, _, _ := registerClass.Call(uintptr(unsafe.Pointer(&cl))); r == 0 {
			s.loginDialog = nil
			return
		}
		registeredLoginClass = true
	}
	work, err := workArea()
	if err != nil {
		s.loginDialog = nil
		return
	}
	w, h := uiScale(520), uiScale(370)
	x, y := work.left+(work.right-work.left-w)/2, work.top+(work.bottom-work.top-h)/2
	if x < work.left {
		x = work.left
	}
	if y < work.top {
		y = work.top
	}
	d.hwnd, _, _ = createWindow.Call(0, uintptr(unsafe.Pointer(className)), uintptr(unsafe.Pointer(wide(modeTitle("喵时 · 安全账号连接")))),
		0x00C80000, coord(x), coord(y), coord(w), coord(h), s.hwnd, 0, instance, 0)
	if d.hwnd == 0 {
		s.loginDialog = nil
		return
	}
	font, _, _ := getStockObject.Call(17) // DEFAULT_GUI_FONT, shared object
	child := func(class, label string, style uintptr, id uintptr, x, y, w, h int32) uintptr {
		handle, _, _ := createWindow.Call(0, uintptr(unsafe.Pointer(wide(class))), uintptr(unsafe.Pointer(wide(label))), wsChild|wsVisible|style,
			coord(uiScale(x)), coord(uiScale(y)), coord(uiScale(w)), coord(uiScale(h)), d.hwnd, id, instance, 0)
		if handle != 0 && font != 0 {
			sendMessage.Call(handle, 0x0030, font, 1)
		} // WM_SETFONT
		return handle
	}
	child("STATIC", "服务器（HTTPS）", 0, 0, 18, 18, 130, 20)
	d.server = child("EDIT", "", wsBorder|wsTabStop|esAutoHScroll, idServerEdit, 18, 41, 354, 26)
	d.probe = child("BUTTON", "检查服务器", wsTabStop, idProbe, 381, 39, 110, 30)
	d.status = child("STATIC", "先检查服务器身份。不会自动连接或保存凭据。", 0, 0, 18, 78, 473, 26)
	d.identity = child("EDIT", "", wsBorder|wsTabStop|esAutoHScroll|0x0800, 0, 18, 105, 473, 26) // ES_READONLY
	child("STATIC", "安全账号登录名", 0, 0, 18, 145, 160, 20)
	d.name = child("EDIT", "", wsBorder|wsTabStop|esAutoHScroll, 0, 18, 169, 473, 26)
	child("STATIC", "密码（只在本次登录时使用）", 0, 0, 18, 205, 260, 20)
	d.password = child("EDIT", "", wsBorder|wsTabStop|esPassword|esAutoHScroll, 0, 18, 229, 473, 26)
	d.login = child("BUTTON", "确认此服务器并登录", wsTabStop, idLogin, 18, 273, 270, 32)
	child("BUTTON", "取消", wsTabStop, idCancelLogin, 381, 273, 110, 32)
	for _, hwnd := range []uintptr{d.server, d.probe, d.status, d.identity, d.name, d.password, d.login} {
		if hwnd == 0 {
			destroyWindow.Call(d.hwnd)
			return
		}
	}
	sendMessage.Call(d.server, 0x00C5, 512, 0) // EM_LIMITTEXT
	sendMessage.Call(d.name, 0x00C5, 64, 0)
	sendMessage.Call(d.password, 0x00C5, 512, 0)
	d.enableCredentials(false)
	prepareTestLogin(d)
	showWindow.Call(d.hwnd, 5)
	setForegroundWindow.Call(d.hwnd)
	setFocus.Call(d.server)
}
func (d *loginDialog) enableCredentials(v bool) {
	setEnabled(d.name, v)
	setEnabled(d.password, v)
	setEnabled(d.login, v)
}
func (d *loginDialog) begin(login bool) {
	if d.busy {
		return
	}
	raw := strings.TrimSpace(readEdit(d.server, 512))
	if raw == "" {
		textFor(d.status, "请输入有效 HTTPS 服务器地址。")
		return
	}
	var name string
	var password []byte
	if login {
		if d.endpoint == nil || raw != d.probedRaw {
			d.enableCredentials(false)
			textFor(d.status, "服务器地址已改变，请重新检查。")
			return
		}
		name = readEdit(d.name, 64)
		password = []byte(readEdit(d.password, 512))
		textFor(d.password, "")
		if name == "" || len(password) == 0 || !allowLoginInput(name, password) {
			clear(password)
			textFor(d.status, "请输入有效账号和密码。")
			restoreTestPassword(d)
			return
		}
	}
	d.busy = true
	setEnabled(d.server, false)
	setEnabled(d.probe, false)
	d.enableCredentials(false)
	if login {
		textFor(d.status, "正在登录刚才确认的服务器…")
	} else {
		textFor(d.status, "正在检查 TLS 和服务器身份…")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 22*time.Second)
	d.cancel = cancel
	serial, endpoint, out, hwnd := d.serial, d.endpoint, d.owner.authResults, d.owner.hwnd
	go func() {
		defer cancel()
		defer clear(password)
		res := loginResult{serial: serial, login: login}
		if login {
			res.connection, res.err = endpoint.login(ctx, endpoint.serverID, name, password)
		} else {
			res.endpoint, res.err = probeUI(ctx, raw)
		}
		out <- res
		postMessage.Call(hwnd, wmAuthResult, 0, 0)
	}()
}
func (d *loginDialog) result(res loginResult) {
	d.busy = false
	d.cancel = nil
	restoreTestPassword(d)
	setEnabled(d.server, allowServerEdit())
	setEnabled(d.probe, true)
	if res.err != nil {
		d.endpoint = nil
		d.probedRaw = ""
		textFor(d.identity, "")
		d.enableCredentials(false)
		textFor(d.status, res.err.Error()+"。请重新检查服务器。")
		return
	}
	if res.login && res.connection != nil {
		d.owner.attachCompanion(res.connection)
		destroyWindow.Call(d.hwnd)
		return
	}
	if res.endpoint == nil {
		textFor(d.status, "服务器尚不可用。")
		return
	}
	d.endpoint = res.endpoint
	d.probedRaw = strings.TrimSpace(readEdit(d.server, 512))
	// Showing this identity before enabling the login button is the user's
	// explicit two-step confirmation. Never reuse saved input.
	textFor(d.status, "已验证 HTTPS；请核对下方完整服务器 ID。")
	textFor(d.identity, res.endpoint.serverID)
	d.enableCredentials(true)
	setFocus.Call(d.name)
}
func loginWindowProc(hwnd uintptr, msg uint32, wParam, lParam uintptr) uintptr {
	s := current
	if s == nil || s.loginDialog == nil || (s.loginDialog.hwnd != 0 && s.loginDialog.hwnd != hwnd) {
		r, _, _ := defWindowProc.Call(hwnd, uintptr(msg), wParam, lParam)
		return r
	}
	d := s.loginDialog
	switch msg {
	case wmCommand:
		id, code := wParam&0xffff, (wParam>>16)&0xffff
		switch id {
		case idProbe:
			d.begin(false)
		case idLogin:
			d.begin(true)
		case idCancelLogin:
			destroyWindow.Call(hwnd)
		case idServerEdit:
			if code == enChange && !d.busy && d.endpoint != nil {
				d.endpoint = nil
				d.probedRaw = ""
				textFor(d.identity, "")
				d.enableCredentials(false)
				textFor(d.status, "服务器地址已改变，请重新检查。")
			}
		}
		return 0
	case wmClose:
		destroyWindow.Call(hwnd)
		return 0
	case wmDestroy:
		if d.cancel != nil {
			d.cancel()
		}
		if d.password != 0 {
			textFor(d.password, "")
		}
		s.loginDialog = nil
		return 0
	}
	r, _, _ := defWindowProc.Call(hwnd, uintptr(msg), wParam, lParam)
	return r
}
func (s *shell) acceptAuthResult() {
	select {
	case res := <-s.authResults:
		if s.loginDialog == nil || s.loginDialog.serial != res.serial {
			// User closed/replaced the explicit login. Discard any late
			// successful session and attempt only its own revocation.
			if res.connection != nil {
				go func(c *companionConnection) {
					ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
					defer cancel()
					_ = c.logout(ctx)
				}(res.connection)
			}
			return
		}
		s.loginDialog.result(res)
	default:
	}
}

func (s *shell) attachCompanion(c *companionConnection) {
	s.demoAppearance = s.a
	s.connection = c
	s.syncEpoch++
	s.syncNotice = "等待首次同步"
	s.poller.attach(c)
	s.poller.setVisible(!s.hidden && !s.suspended)
	s.startSync()
	s.syncTick()
}
func (s *shell) startSync() {
	if s.connection == nil || s.hidden || s.suspended || s.syncTimer {
		return
	}
	id, _, _ := setTimer.Call(s.hwnd, 2, 1000, 0)
	s.syncTimer = id != 0
	if !s.syncTimer {
		s.syncNotice = "无法启动同步"
	}
}
func (s *shell) stopSync() {
	if s.syncTimer {
		killTimer.Call(s.hwnd, 2)
		s.syncTimer = false
	}
}
func (s *shell) changeSyncedAppearance(next appearance) {
	if s.a == next {
		return
	}
	if err := s.tryAppearance(next); err != nil {
		s.syncNotice = "猫咪素材暂不可用"
		s.trustedDisplay = false
	}
}
func (s *shell) renderCompanion() {
	display, ok := s.poller.display(time.Now())
	s.trustedDisplay = ok
	if !ok {
		s.changeSyncedAppearance(s.demoAppearance)
		return
	}
	a := appearance{pose: home}
	for i, b := range breeds {
		if b.key == display.Breed {
			a.breed = i
			break
		}
	}
	if display.HasCountdown && !display.AwaitingPhone {
		a.pose = study
	}
	s.changeSyncedAppearance(a)
}
func (s *shell) syncTick() {
	if s.connection == nil || s.hidden || s.suspended {
		return
	}
	s.renderCompanion()
	if !s.pollBusy && s.poller.due(time.Now()) {
		s.pollBusy = true
		if s.pollResults == nil {
			s.pollResults = make(chan nativePollResult, 1)
		}
		p, epoch, hwnd, out := &s.poller, s.syncEpoch, s.hwnd, s.pollResults
		go func() {
			_, err := p.pollIfDue(context.Background(), time.Now())
			out <- nativePollResult{epoch: epoch, err: err}
			postMessage.Call(hwnd, wmPollResult, 0, 0)
		}()
	}
	s.refreshTrayText()
}
func (s *shell) acceptPollResult() {
	select {
	case r := <-s.pollResults:
		s.pollBusy = false
		if r.epoch != s.syncEpoch || s.connection == nil {
			return
		}
		if r.err != nil {
			s.syncNotice = r.err.Error()
			if errors.Is(r.err, errCompanionLogin) || errors.Is(r.err, errDifferentServer) || errors.Is(r.err, errCompanionUnsupported) {
				s.poller.disconnect()
				s.connection = nil
				s.syncEpoch++
				s.stopSync()
				s.trustedDisplay = false
				s.changeSyncedAppearance(s.demoAppearance)
				s.refreshTrayText()
				return
			}
		} else {
			s.syncNotice = "未取得可信同步"
		}
		s.renderCompanion()
		s.refreshTrayText()
	default:
	}
}
func (s *shell) invalidateSyncForEnvironment(reason string) {
	if s.connection == nil {
		return
	}
	s.syncEpoch++
	s.poller.setVisible(false)
	s.trustedDisplay = false
	s.syncNotice = reason
	s.changeSyncedAppearance(s.demoAppearance)
	if !s.hidden && !s.suspended {
		s.poller.setVisible(true)
		s.startSync()
	} else {
		s.stopSync()
	}
	s.refreshTrayText()
}

func (s *shell) disconnectCompanion() {
	c := s.connection
	s.connection = nil
	s.syncEpoch++
	s.poller.disconnect()
	s.stopSync()
	s.trustedDisplay = false
	s.syncNotice = "本机已退出；正在撤销会话"
	s.changeSyncedAppearance(s.demoAppearance)
	s.refreshTrayText()
	if c == nil {
		return
	}
	hwnd, epoch := s.hwnd, s.syncEpoch
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 12*time.Second)
		defer cancel()
		err := c.logout(ctx)
		var result uintptr
		if err != nil {
			result = 1
		}
		postMessage.Call(hwnd, wmLogoutResult, uintptr(epoch), result)
	}()
}
func (s *shell) displayLines() (string, string) {
	a, b := s.rawDisplayLines()
	return modeStatus(a), b
}
func (s *shell) rawDisplayLines() (string, string) {
	if s.connection == nil {
		if s.syncNotice != "" {
			return "喵时 · 离线演示", s.syncNotice
		}
		return "喵时 · 离线演示", "未连接账号"
	}
	if !s.trustedDisplay {
		return "喵时 · 本地演示", s.syncNotice
	}
	v, ok := s.poller.display(time.Now())
	if !ok {
		return "喵时 · 本地演示", "同步已过期"
	}
	mood := map[string]string{"resting": "平静", "needsCare": "想要陪伴", "playful": "亲近"}[v.Vibe]
	line := "小屋猫咪：" + mood
	if v.HasCountdown {
		if v.AwaitingPhone {
			line = "专注：等待手机确认"
		} else {
			line = fmt.Sprintf("本人专注剩余约 %02d:%02d", v.RemainingSeconds/60, v.RemainingSeconds%60)
		}
	}
	return line, "最近同步 " + v.ObservedAt.Local().Format("15:04:05")
}
func (s *shell) refreshTrayText() {
	line1, line2 := s.displayLines()
	text := line1 + " · " + line2
	if !s.tray || text == s.lastTrayText {
		return
	}
	d := s.trayData()
	d.flags = 4
	if ok, _, _ := notifyIcon.Call(1, uintptr(unsafe.Pointer(&d))); ok != 0 {
		s.lastTrayText = text
	}
}

//go:build windows && amd64

package main

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"syscall"
	"unsafe"
)

// Win32 layered window and notification-area API. No service, hooks,
// persistent settings, network, startup entry or global hotkey.
var (
	user32                = syscall.NewLazyDLL("user32.dll")
	kernel32              = syscall.NewLazyDLL("kernel32.dll")
	gdi32                 = syscall.NewLazyDLL("gdi32.dll")
	shell32               = syscall.NewLazyDLL("shell32.dll")
	registerClass         = user32.NewProc("RegisterClassExW")
	createWindow          = user32.NewProc("CreateWindowExW")
	defWindowProc         = user32.NewProc("DefWindowProcW")
	destroyWindow         = user32.NewProc("DestroyWindow")
	loadIcon              = user32.NewProc("LoadIconW")
	loadCursor            = user32.NewProc("LoadCursorW")
	showWindow            = user32.NewProc("ShowWindow")
	setWindowPos          = user32.NewProc("SetWindowPos")
	getWindowRect         = user32.NewProc("GetWindowRect")
	getCursorPos          = user32.NewProc("GetCursorPos")
	setCapture            = user32.NewProc("SetCapture")
	releaseCapture        = user32.NewProc("ReleaseCapture")
	getCapture            = user32.NewProc("GetCapture")
	getWindowLong         = user32.NewProc("GetWindowLongPtrW")
	setWindowLong         = user32.NewProc("SetWindowLongPtrW")
	updateLayered         = user32.NewProc("UpdateLayeredWindow")
	getMessage            = user32.NewProc("GetMessageW")
	translateMessage      = user32.NewProc("TranslateMessage")
	dispatchMessage       = user32.NewProc("DispatchMessageW")
	postQuitMessage       = user32.NewProc("PostQuitMessage")
	postMessage           = user32.NewProc("PostMessageW")
	createPopupMenu       = user32.NewProc("CreatePopupMenu")
	appendMenu            = user32.NewProc("AppendMenuW")
	destroyMenu           = user32.NewProc("DestroyMenu")
	trackPopupMenu        = user32.NewProc("TrackPopupMenu")
	setForegroundWindow   = user32.NewProc("SetForegroundWindow")
	registerWindowMessage = user32.NewProc("RegisterWindowMessageW")
	systemParametersInfo  = user32.NewProc("SystemParametersInfoW")
	setProcessDPIAware    = user32.NewProc("SetProcessDPIAware")
	validateRect          = user32.NewProc("ValidateRect")
	messageBox            = user32.NewProc("MessageBoxW")
	getModuleHandle       = kernel32.NewProc("GetModuleHandleW")
	createDC              = gdi32.NewProc("CreateCompatibleDC")
	createDIBSection      = gdi32.NewProc("CreateDIBSection")
	selectObject          = gdi32.NewProc("SelectObject")
	deleteObject          = gdi32.NewProc("DeleteObject")
	deleteDC              = gdi32.NewProc("DeleteDC")
	notifyIcon            = shell32.NewProc("Shell_NotifyIconW")
)

const (
	wsPopup          = 0x80000000
	wsExLayered      = 0x00080000
	wsExToolWindow   = 0x80
	wsExNoActivate   = 0x08000000
	wsExTransparent  = 0x20
	wmDestroy        = 0x0002
	wmClose          = 0x0010
	wmPaint          = 0x000F
	wmMouseActivate  = 0x0021
	wmDisplayChange  = 0x007E
	wmMouseMove      = 0x0200
	wmLButtonDown    = 0x0201
	wmLButtonUp      = 0x0202
	wmRButtonUp      = 0x0205
	wmCaptureChanged = 0x0215
	wmCancelMode     = 0x001F
	wmTray           = 0x8001
	swpNoSize        = 0x0001
	swpNoMove        = 0x0002
	swpNoZOrder      = 0x0004
	swpNoActivate    = 0x0010
	swpFrameChanged  = 0x0020
	swpShowWindow    = 0x0040
	mfChecked        = 0x0008
	mfSeparator      = 0x0800
	mfGrayed         = 0x0001
	idTop            = 100
	idPass           = 101
	idHide           = 102
	idReset          = 103
	idStudy          = 104
	idQuit           = 105
	idBreed          = 200
)

var (
	hwndTopmost   = ^uintptr(0)
	hwndNoTopmost = ^uintptr(1)
	gwlExStyle    = ^uintptr(19) // -20
	hgdiError     = ^uintptr(0)
)

type wndClass struct {
	size, style                   uint32
	wndProc                       uintptr
	clsExtra, wndExtra            int32
	instance, icon, cursor, brush uintptr
	menuName, className           *uint16
	iconSmall                     uintptr
}
type message struct {
	hwnd           uintptr
	message        uint32
	wParam, lParam uintptr
	time           uint32
	pt             point
	private        uint32
}
type bitmapInfo struct {
	size                   uint32
	width, height          int32
	planes, bits           uint16
	compression, sizeImage uint32
	xPels, yPels           int32
	colors, important      uint32
}
type blend struct{ op, flags, alpha, format byte }
type size struct{ w, h int32 }
type notifyData struct {
	size                uint32
	hwnd                uintptr
	id, flags, callback uint32
	icon                uintptr
	tip                 [128]uint16
	state, stateMask    uint32
	info                [256]uint16
	version             uint32
	title               [64]uint16
	infoFlags           uint32
	guid                [16]byte
	balloonIcon         uintptr
}

// amd64 ABI layout guards, since the shell is cross-compiled without a C SDK.
var (
	_ [80 - unsafe.Sizeof(wndClass{})]byte
	_ [unsafe.Sizeof(wndClass{}) - 80]byte
	_ [48 - unsafe.Sizeof(message{})]byte
	_ [unsafe.Sizeof(message{}) - 48]byte
	_ [40 - unsafe.Sizeof(bitmapInfo{})]byte
	_ [unsafe.Sizeof(bitmapInfo{}) - 40]byte
	_ [976 - unsafe.Sizeof(notifyData{})]byte
	_ [unsafe.Sizeof(notifyData{}) - 976]byte
)

type shell struct {
	hwnd, icon, taskbarCreated        uintptr
	dir                               string
	a                                 appearance
	top, pass, hidden, tray, dragging bool
	dragCursor, dragOrigin            point
}

var current *shell

func wide(s string) *uint16 { return syscall.StringToUTF16Ptr(s) }
func coord(n int32) uintptr { return uintptr(int64(n)) }

func main() {
	runtime.LockOSThread()
	if err := run(); err != nil {
		messageBox.Call(0, uintptr(unsafe.Pointer(wide("桌宠原型无法启动或显示。请检查解压目录中的 assets 文件夹。\n"+err.Error()))), uintptr(unsafe.Pointer(wide("喵时 · 离线演示"))), 0x10)
	}
}

func run() error {
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	s := &shell{dir: filepath.Join(filepath.Dir(exe), "assets")}
	pixels, err := loadPet(s.dir, s.a)
	if err != nil {
		return fmt.Errorf("asset: %w", err)
	}
	setProcessDPIAware.Call()
	instance, _, _ := getModuleHandle.Call(0)
	s.icon, _, _ = loadIcon.Call(0, 32512) // shared application icon
	cursor, _, _ := loadCursor.Call(0, 32512)
	className := wide("MeowFocusOfflinePetShell")
	class := wndClass{size: uint32(unsafe.Sizeof(wndClass{})), wndProc: syscall.NewCallback(windowProc), instance: instance, icon: s.icon, cursor: cursor, className: className, iconSmall: s.icon}
	if r, _, e := registerClass.Call(uintptr(unsafe.Pointer(&class))); r == 0 {
		return fmt.Errorf("RegisterClassEx: %w", e)
	}
	s.taskbarCreated, _, _ = registerWindowMessage.Call(uintptr(unsafe.Pointer(wide("TaskbarCreated"))))
	if s.taskbarCreated == 0 {
		return errors.New("无法注册托盘恢复事件")
	}
	current = s
	defer func() { current = nil }()
	work, err := workArea()
	if err != nil {
		return err
	}
	p := resetPosition(work, side)
	s.hwnd, _, _ = createWindow.Call(wsExLayered|wsExToolWindow|wsExNoActivate, uintptr(unsafe.Pointer(className)), uintptr(unsafe.Pointer(wide("喵时 · 离线演示"))), wsPopup, coord(p.x), coord(p.y), side, side, 0, 0, instance, 0)
	if s.hwnd == 0 {
		return errors.New("无法创建透明小窗")
	}
	defer func() {
		if s.hwnd != 0 {
			destroyWindow.Call(s.hwnd)
		}
	}()
	if err = s.draw(pixels); err != nil {
		return err
	}
	// Never enable a mouse-transparent or hidden pet without an independent
	// exit path. If registration fails, terminate rather than strand a window.
	if !s.addTray() {
		return errors.New("无法创建通知区域控制菜单")
	}
	showWindow.Call(s.hwnd, 4) // SW_SHOWNOACTIVATE
	for {
		var m message
		r, _, e := getMessage.Call(uintptr(unsafe.Pointer(&m)), 0, 0, 0)
		switch int32(r) {
		case -1:
			return fmt.Errorf("GetMessage: %w", e)
		case 0:
			return nil
		default:
			translateMessage.Call(uintptr(unsafe.Pointer(&m)))
			dispatchMessage.Call(uintptr(unsafe.Pointer(&m)))
		}
	}
}

func workArea() (rect, error) {
	var r rect
	if ok, _, e := systemParametersInfo.Call(0x0030, 0, uintptr(unsafe.Pointer(&r)), 0); ok == 0 {
		return r, fmt.Errorf("SPI_GETWORKAREA: %w", e)
	}
	return r, nil
}

func (s *shell) draw(pixels []byte) error {
	if len(pixels) != side*side*4 {
		return errors.New("invalid surface")
	}
	dc, _, e := createDC.Call(0)
	if dc == 0 {
		return fmt.Errorf("CreateCompatibleDC: %w", e)
	}
	defer deleteDC.Call(dc)
	bi := bitmapInfo{size: 40, width: side, height: -side, planes: 1, bits: 32}
	var bits unsafe.Pointer
	bm, _, e := createDIBSection.Call(dc, uintptr(unsafe.Pointer(&bi)), 0, uintptr(unsafe.Pointer(&bits)), 0, 0)
	if bm == 0 || bits == nil {
		if bm != 0 {
			deleteObject.Call(bm)
		}
		return fmt.Errorf("CreateDIBSection: %w", e)
	}
	defer deleteObject.Call(bm)
	copy(unsafe.Slice((*byte)(bits), len(pixels)), pixels)
	prev, _, e := selectObject.Call(dc, bm)
	if prev == 0 || prev == hgdiError {
		return fmt.Errorf("SelectObject: %w", e)
	}
	defer selectObject.Call(dc, prev)
	src := point{}
	dim := size{side, side}
	mix := blend{alpha: 255, format: 1} // AC_SRC_OVER / AC_SRC_ALPHA
	r, _, e := updateLayered.Call(s.hwnd, 0, 0, uintptr(unsafe.Pointer(&dim)), dc, uintptr(unsafe.Pointer(&src)), 0, uintptr(unsafe.Pointer(&mix)), 2)
	if r == 0 {
		return fmt.Errorf("UpdateLayeredWindow: %w", e)
	}
	return nil
}

func (s *shell) trayData() notifyData {
	d := notifyData{size: uint32(unsafe.Sizeof(notifyData{})), hwnd: s.hwnd, id: 1, flags: 7, callback: wmTray, icon: s.icon}
	copy(d.tip[:], syscall.StringToUTF16("喵时 · 离线演示（右键菜单）"))
	return d
}

func (s *shell) addTray() bool {
	d := s.trayData()
	ok, _, _ := notifyIcon.Call(0, uintptr(unsafe.Pointer(&d))) // NIM_ADD, v3 callback semantics
	if ok == 0 {
		ok, _, _ = notifyIcon.Call(1, uintptr(unsafe.Pointer(&d)))
	} // already present after DPI notification
	s.tray = ok != 0
	return s.tray
}
func (s *shell) removeTray() {
	if s.tray {
		d := s.trayData()
		notifyIcon.Call(2, uintptr(unsafe.Pointer(&d)))
		s.tray = false
	}
}
func (s *shell) reset() {
	if r, err := workArea(); err == nil {
		p := resetPosition(r, side)
		setWindowPos.Call(s.hwnd, 0, coord(p.x), coord(p.y), 0, 0, swpNoSize|swpNoZOrder|swpNoActivate)
	}
}
func (s *shell) setTop(v bool) {
	z := hwndNoTopmost
	if v {
		z = hwndTopmost
	}
	if r, _, _ := setWindowPos.Call(s.hwnd, z, 0, 0, 0, 0, swpNoSize|swpNoMove|swpNoActivate); r != 0 {
		s.top = v
	}
}
func (s *shell) setPass(v bool) {
	if v && !s.tray {
		return
	}
	style, _, _ := getWindowLong.Call(s.hwnd, gwlExStyle)
	if style == 0 {
		return
	}
	next := style &^ wsExTransparent
	if v {
		next |= wsExTransparent
	}
	if r, _, _ := setWindowLong.Call(s.hwnd, gwlExStyle, next); r != 0 {
		s.pass = v
		setWindowPos.Call(s.hwnd, 0, 0, 0, 0, 0, swpNoSize|swpNoMove|swpNoZOrder|swpNoActivate|swpFrameChanged)
	}
}
func (s *shell) setHidden(v bool) {
	if v && !s.tray {
		return
	}
	s.hidden = v
	if v {
		showWindow.Call(s.hwnd, 0)
	} else {
		s.reset()
		showWindow.Call(s.hwnd, 4)
	}
}
func (s *shell) changeAppearance(next appearance) {
	pixels, err := loadPet(s.dir, next)
	if err == nil {
		err = s.draw(pixels)
	}
	if err != nil {
		messageBox.Call(s.hwnd, uintptr(unsafe.Pointer(wide("猫咪素材不可用，已保留当前形象。"))), uintptr(unsafe.Pointer(wide("喵时 · 离线演示"))), 0x30)
		return
	}
	s.a = next
}
func (s *shell) menu() {
	menu, _, _ := createPopupMenu.Call()
	if menu == 0 {
		return
	}
	defer destroyMenu.Call(menu)
	add := func(id uintptr, label string, flag uintptr) {
		appendMenu.Call(menu, flag, id, uintptr(unsafe.Pointer(wide(label))))
	}
	checked := func(v bool) uintptr {
		if v {
			return mfChecked
		}
		return 0
	}
	add(0, "喵时 · 离线演示（未连接账号）", mfGrayed)
	add(0, "", mfSeparator)
	add(idTop, "保持置顶", checked(s.top))
	add(idPass, "点击穿透（托盘可取消）", checked(s.pass))
	add(idHide, "隐藏桌宠", checked(s.hidden))
	add(idReset, "回到屏幕右下角", 0)
	add(0, "", mfSeparator)
	add(idStudy, "专注姿势（仅演示）", checked(s.a.pose == study))
	for i, b := range breeds {
		add(uintptr(idBreed+i), b.label, checked(s.a.breed == i))
	}
	add(0, "", mfSeparator)
	add(idQuit, "退出桌宠", 0)
	var p point
	if r, _, _ := getCursorPos.Call(uintptr(unsafe.Pointer(&p))); r == 0 {
		return
	}
	// Foreground request only for the user's explicit menu gesture; the pet
	// does not steal focus merely by appearing or being dragged.
	setForegroundWindow.Call(s.hwnd)
	id, _, _ := trackPopupMenu.Call(menu, 0x0100|0x0002|0x0080, coord(p.x), coord(p.y), 0, s.hwnd, 0)
	postMessage.Call(s.hwnd, 0, 0, 0)
	switch id {
	case idTop:
		s.setTop(!s.top)
	case idPass:
		s.setPass(!s.pass)
	case idHide:
		s.setHidden(!s.hidden)
	case idReset:
		s.setHidden(false)
		s.reset()
	case idStudy:
		a := s.a
		if a.pose == home {
			a.pose = study
		} else {
			a.pose = home
		}
		s.changeAppearance(a)
	case idQuit:
		destroyWindow.Call(s.hwnd)
	default:
		if id >= idBreed && id < idBreed+uintptr(len(breeds)) {
			a := s.a
			a.breed = int(id - idBreed)
			s.changeAppearance(a)
		}
	}
}

func windowProc(hwnd uintptr, msg uint32, wParam, lParam uintptr) uintptr {
	s := current
	if s == nil || (s.hwnd != 0 && hwnd != s.hwnd) {
		r, _, _ := defWindowProc.Call(hwnd, uintptr(msg), wParam, lParam)
		return r
	}
	if uintptr(msg) == s.taskbarCreated && s.taskbarCreated != 0 && s.hwnd != 0 {
		// Explorer restart: recover the sole independent control path. If
		// unavailable, quit instead of leaving a hidden/uncontrollable pet.
		s.tray = false
		if !s.addTray() {
			destroyWindow.Call(hwnd)
		}
		return 0
	}
	switch msg {
	case wmMouseActivate:
		return 3 // MA_NOACTIVATE
	case wmPaint:
		validateRect.Call(hwnd, 0)
		return 0
	case wmLButtonDown:
		if !s.pass {
			var r rect
			p, _, _ := getCursorPos.Call(uintptr(unsafe.Pointer(&s.dragCursor)))
			q, _, _ := getWindowRect.Call(hwnd, uintptr(unsafe.Pointer(&r)))
			if p != 0 && q != 0 {
				s.dragOrigin = point{r.left, r.top}
				setCapture.Call(hwnd)
				h, _, _ := getCapture.Call()
				s.dragging = h == hwnd
			}
		}
		return 0
	case wmMouseMove:
		if s.dragging {
			var p point
			if r, _, _ := getCursorPos.Call(uintptr(unsafe.Pointer(&p))); r != 0 {
				setWindowPos.Call(hwnd, 0, coord(s.dragOrigin.x+p.x-s.dragCursor.x), coord(s.dragOrigin.y+p.y-s.dragCursor.y), 0, 0, swpNoSize|swpNoZOrder|swpNoActivate)
			}
		}
		return 0
	case wmLButtonUp, wmCancelMode, wmCaptureChanged:
		if s.dragging {
			s.dragging = false
			h, _, _ := getCapture.Call()
			if h == hwnd {
				releaseCapture.Call()
			}
		}
		return 0
	case wmRButtonUp:
		s.menu()
		return 0
	case wmTray:
		if lParam == wmRButtonUp || lParam == wmLButtonUp {
			s.menu()
		}
		return 0
	case wmDisplayChange:
		s.reset()
		return 0
	case wmClose:
		destroyWindow.Call(hwnd)
		return 0
	case wmDestroy:
		s.removeTray()
		s.hwnd = 0
		postQuitMessage.Call(0)
		return 0
	}
	r, _, _ := defWindowProc.Call(hwnd, uintptr(msg), wParam, lParam)
	return r
}

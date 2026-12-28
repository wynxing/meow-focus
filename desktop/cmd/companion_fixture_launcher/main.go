//go:build companion_ui_fixture

// This console launcher is separate from the release desktop executable.
// It starts only its bundled ephemeral fixture + fixture-tagged GUI.
package main

import (
	"bufio"
	"context"
	"fmt"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"time"

	"github.com/wynxing/meow-focus/desktop/internal/companionfixture"
)

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "无法完成隔离验收：", err)
		fmt.Fprintln(os.Stderr, "按 Enter 关闭。")
		_, _ = bufio.NewReader(os.Stdin).ReadString('\n')
		os.Exit(1)
	}
}
func run() error {
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt)
	defer cancel()
	exe, err := os.Executable()
	if err != nil {
		return fmt.Errorf("无法定位验收工具")
	}
	dir := filepath.Dir(exe)
	server, ready, err := companionfixture.StartServer(ctx, filepath.Join(dir, "MeowFocus-FixtureServer.exe"))
	if err != nil {
		return fmt.Errorf("本机隔离服务启动失败")
	}
	defer server.Stop()
	pet, err := companionfixture.StartPet(ctx, filepath.Join(dir, "MeowFocus-FixturePet.exe"), ready.Offer)
	if err != nil {
		return fmt.Errorf("隔离桌宠启动失败")
	}
	defer pet.Stop()
	phone, err := companionfixture.NewPhone(ready)
	if err != nil {
		return fmt.Errorf("虚构手机初始化失败")
	}
	fmt.Println("=== 喵时 · 本机隔离联动验收 ===")
	fmt.Println("真实 Go 后端，虚构手机和账号；不会连接现网或安装系统证书。")
	fmt.Println("桌宠已打开登录窗，请点击「检查服务器」→「确认此服务器并登录」。虚构凭据已填入。")
	fmt.Println("登录后请在托盘上停留或右键菜单查看「最近同步」。")
	fmt.Println("每个状态变化最多等 30 秒；隐藏时暂停，重新显示后会立即同步。")
	menu := func() {
		fmt.Println("\n1 本人开始专注 25 分钟   2 本人取消")
		fmt.Println("3 搭档开始专注 40 分钟   4 搭档取消")
		fmt.Println("5 进入冷静期             6 撤销冷静期")
		fmt.Println("q 退出并清理两份本机进程")
		fmt.Print("模拟手机操作 > ")
	}
	lines := make(chan string)
	go func() {
		scanner := bufio.NewScanner(os.Stdin)
		for scanner.Scan() {
			select {
			case lines <- strings.TrimSpace(scanner.Text()):
			case <-ctx.Done():
				return
			}
		}
		close(lines)
	}()
	menu()
	for {
		select {
		case <-ctx.Done():
			return nil
		case <-pet.Done:
			fmt.Println("\n桌宠已退出，正在清理隔离服务。")
			return nil
		case <-server.Done:
			return fmt.Errorf("隔离服务已停止")
		case command, ok := <-lines:
			if !ok || strings.EqualFold(command, "q") {
				return nil
			}
			if command == "" {
				menu()
				continue
			}
			actionCtx, stop := context.WithTimeout(ctx, 10*time.Second)
			note, err := phone.Action(actionCtx, command)
			stop()
			if err != nil {
				fmt.Println(err)
			} else {
				fmt.Println(note)
			}
			menu()
		}
	}
}

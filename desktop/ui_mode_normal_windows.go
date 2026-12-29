//go:build windows && amd64 && !companion_ui_fixture

package main

import "context"

func initTestUI() error                                 { return nil }
func startTestUI(s *shell)                              {}
func modeTitle(s string) string                         { return s }
func modeStatus(s string) string                        { return s }
func prepareTestLogin(d *loginDialog)                   {}
func restoreTestPassword(d *loginDialog)                {}
func allowServerEdit() bool                             { return true }
func allowLoginInput(name string, password []byte) bool { return true }
func probeUI(ctx context.Context, raw string) (*companionEndpoint, error) {
	return probeCompanion(ctx, raw, "")
}

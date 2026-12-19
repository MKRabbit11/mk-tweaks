// PC Tweaker launcher: elevates itself, extracts the embedded script into a
// locked-down folder only admins can write to, runs it, then cleans up.
//
// The console window is always hidden, so closing a stray black window cannot
// kill the app. Problems are shown in a message box and saved to a log file.
//
// Flags: --tray      start hidden in the system tray (used by the sign-in task)
//
//	--elevated  internal: set on the elevated relaunch so a failed UAC prompt cannot loop
package main

import (
	_ "embed"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

//go:embed OptimizeV1.ps1
var script []byte

func hasArg(name string) bool {
	for _, a := range os.Args[1:] {
		if strings.EqualFold(a, name) {
			return true
		}
	}
	return false
}

func isAdmin() bool {
	// IsUserAnAdmin reports whether this process token is elevated
	r, _, _ := syscall.NewLazyDLL("shell32.dll").NewProc("IsUserAnAdmin").Call()
	return r != 0
}

func relaunchAsAdmin() error {
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	args := "--elevated"
	if hasArg("--tray") {
		args += " --tray"
	}
	shell32 := syscall.NewLazyDLL("shell32.dll")
	proc := shell32.NewProc("ShellExecuteW")
	verb, _ := syscall.UTF16PtrFromString("runas")
	file, _ := syscall.UTF16PtrFromString(exe)
	argp, _ := syscall.UTF16PtrFromString(args)
	r, _, _ := proc.Call(0, uintptr(unsafe.Pointer(verb)), uintptr(unsafe.Pointer(file)), uintptr(unsafe.Pointer(argp)), 0, 1)
	if r <= 32 {
		return fmt.Errorf("administrator permission was not granted (code %d)", r)
	}
	return nil
}

// hideConsole hides this program's console window so no black window sits behind the app.
func hideConsole() {
	hwnd, _, _ := syscall.NewLazyDLL("kernel32.dll").NewProc("GetConsoleWindow").Call()
	if hwnd != 0 {
		syscall.NewLazyDLL("user32.dll").NewProc("ShowWindow").Call(hwnd, 0)
	}
}

// fail tells the user what went wrong. A message box works even with the console hidden.
func fail(msg string) {
	text, _ := syscall.UTF16PtrFromString(msg)
	caption, _ := syscall.UTF16PtrFromString("MK Tweaks")
	syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW").Call(0, uintptr(unsafe.Pointer(text)), uintptr(unsafe.Pointer(caption)), 0x10)
}

// tail returns the last n bytes of a text file (best effort).
func tail(path string, n int) string {
	b, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	if len(b) > n {
		b = b[len(b)-n:]
	}
	return strings.TrimSpace(string(b))
}

// cleanOldRuns removes work folders left behind by earlier runs that were killed.
func cleanOldRuns(root, keep string) {
	entries, err := os.ReadDir(root)
	if err != nil {
		return
	}
	for _, e := range entries {
		if !e.IsDir() || !strings.HasPrefix(e.Name(), "run-") {
			continue
		}
		p := filepath.Join(root, e.Name())
		if p == keep {
			continue
		}
		if info, err := e.Info(); err == nil && time.Since(info.ModTime()) > 10*time.Minute {
			os.RemoveAll(p)
		}
	}
}

func main() {
	tray := hasArg("--tray")
	if !isAdmin() {
		if hasArg("--elevated") {
			fail("Still not running as administrator after the permission prompt, so I stopped instead of retrying.")
			return
		}
		if err := relaunchAsAdmin(); err != nil {
			fail(err.Error())
		}
		return
	}
	hideConsole()
	// ProgramData\PCTweaker is created by an admin; remove inherited rights so
	// regular users (and malware running as them) cannot swap the script.
	root := filepath.Join(os.Getenv("ProgramData"), "PCTweaker")
	if err := os.MkdirAll(root, 0o755); err != nil {
		fail(fmt.Sprintf("Could not create %s: %v", root, err))
		return
	}
	dir, err := os.MkdirTemp(root, "run-")
	if err != nil {
		fail(fmt.Sprintf("Could not create a work folder: %v", err))
		return
	}
	defer os.RemoveAll(dir)
	cleanOldRuns(root, dir)
	lock := exec.Command("icacls", dir, "/inheritance:r", "/grant:r", "*S-1-5-18:(OI)(CI)F", "*S-1-5-32-544:(OI)(CI)F")
	lock.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	if out, err := lock.CombinedOutput(); err != nil {
		fail(fmt.Sprintf("Could not lock the work folder: %v %s", err, string(out)))
		return
	}
	path := filepath.Join(dir, "OptimizeV1.ps1")
	if err := os.WriteFile(path, script, 0o600); err != nil {
		fail(fmt.Sprintf("Could not write the script: %v", err))
		return
	}
	logPath := filepath.Join(os.Getenv("APPDATA"), "PCTweaker-last-run.txt")
	logFile, lerr := os.Create(logPath)
	psArgs := []string{"-NoProfile", "-ExecutionPolicy", "Bypass", "-File", path}
	if tray {
		psArgs = append(psArgs, "-Tray")
	}
	cmd := exec.Command("powershell.exe", psArgs...)
	cmd.Env = append(os.Environ(), "OPTIMIZEV1_HIDDEN=1")
	if exe, err := os.Executable(); err == nil {
		cmd.Env = append(cmd.Env, "OPTIMIZEV1_EXE="+exe)
	}
	if lerr == nil {
		cmd.Stdout, cmd.Stderr = logFile, logFile
	}
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	runErr := cmd.Run()
	if logFile != nil {
		logFile.Close()
	}
	if runErr != nil {
		msg := "MK Tweaks stopped with an error."
		if t := tail(logPath, 1500); t != "" {
			msg += "\n\n" + t
		}
		msg += "\n\n(Saved to " + logPath + ")"
		fail(msg)
	}
}

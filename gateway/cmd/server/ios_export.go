// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// 把 workbuddy2api 网关以 iOS 静态库（c-archive）形式提供，供原生 App 内嵌调用。
//
// 只在 -buildmode=c-archive 时编进库：普通 `go build ./cmd/server` 不会包含本文件。
// App 侧通过 WbStart / WbStop / WbStatus 三个函数控制网关，数据目录在 App 沙盒内。

//go:build carchive

package main

/*
#include <stdlib.h>
*/
import "C"

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"net"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
	"unsafe"

	"github.com/yreidev/workbuddy2api-panel/internal/debuglog"
	"github.com/yreidev/workbuddy2api-panel/internal/selfupdate"
	"github.com/yreidev/workbuddy2api-panel/internal/upstream"
)

// 运行时状态（进程内单实例）。
var (
	iosMu      sync.Mutex
	iosCancel  context.CancelFunc
	iosDone    chan struct{}
	iosAddr    string
	iosDataDir string
	iosAPIKey  string
	iosStarted time.Time
	iosErr     string
	iosLogFile *os.File
	// iosStopping 停机进行中：此时 iosCancel 已调用但运行协程还没退出，
	// 用来挡住并发 WbStart（否则会误报「已在运行」后又把状态清掉）。
	iosStopping bool
	// iosStarting 启动进行中：耗时准备（读配置、占端口、探测更新）在锁外做，
	// 期间 WbStatus 仍能立刻返回，不会把 App 主线程卡住。
	iosStarting bool
)

// WbStart 启动网关。
//
// 入参：数据目录（App 沙盒，绝对路径）、监听地址（空 = 127.0.0.1:7863）、api_key（空 = 用配置里的）。
// 返回值：成功返回 NULL；失败返回错误信息字符串（须用 WbFree 释放）。
//
//export WbStart
func WbStart(cDataDir, cListen, cAPIKey *C.char) *C.char {
	dataDir := strings.TrimSpace(C.GoString(cDataDir))
	listen := strings.TrimSpace(C.GoString(cListen))
	apiKey := strings.TrimSpace(C.GoString(cAPIKey))
	if err := iosStart(dataDir, listen, apiKey); err != nil {
		return C.CString(err.Error())
	}
	return nil
}

// WbStop 停止网关（优雅停机，最多 8 秒）。返回 NULL 表示成功。
//
//export WbStop
func WbStop() *C.char {
	if err := iosStop(); err != nil {
		return C.CString(err.Error())
	}
	return nil
}

// WbStatus 返回状态快照 JSON（须用 WbFree 释放）。
//
//export WbStatus
func WbStatus() *C.char {
	return C.CString(iosStatusJSON())
}

// WbVersion 返回网关版本号（须用 WbFree 释放）。
//
//export WbVersion
func WbVersion() *C.char {
	return C.CString(appVersion)
}

// WbFree 释放本库返回的 C 字符串。
//
//export WbFree
func WbFree(p unsafe.Pointer) {
	C.free(p)
}

// iosStart 在 dataDir 里准备配置与目录后启动网关，监听就绪才返回。
//
// 耗时操作（读配置、占端口、更新探测）都在锁外做：WbStatus 只需要短暂的锁，
// 不会因为启动过程把调用方（App 主线程）卡住。启动中重复调用会被拒绝。
func iosStart(dataDir, listen, apiKey string) error {
	iosMu.Lock()
	if iosStopping {
		iosMu.Unlock()
		return fmt.Errorf("网关正在停止，请稍后再启动")
	}
	if iosStarting {
		iosMu.Unlock()
		return fmt.Errorf("网关正在启动，请稍后再试")
	}
	if iosCancel != nil {
		addr := iosAddr
		iosMu.Unlock()
		return fmt.Errorf("网关已在运行：%s", addr)
	}
	if dataDir == "" {
		iosMu.Unlock()
		return fmt.Errorf("数据目录不能为空")
	}
	iosStarting = true
	iosMu.Unlock()

	started := false
	defer func() {
		if !started {
			iosMu.Lock()
			iosStarting = false
			iosMu.Unlock()
		}
	}()

	if listen == "" {
		listen = "127.0.0.1:7863"
	}
	if err := os.MkdirAll(filepath.Join(dataDir, "auths"), 0o700); err != nil {
		return fmt.Errorf("创建 auths 目录失败：%w", err)
	}
	if err := os.MkdirAll(filepath.Join(dataDir, "data"), 0o700); err != nil {
		return fmt.Errorf("创建 data 目录失败：%w", err)
	}

	// 日志：写到数据目录 gateway.log（启动时超过 5 MiB 先轮转一次）。
	// os.Stderr 也要指向该文件：run() 里会把 log 输出重设为 os.Stderr + 面板日志缓冲，
	// 两处都指到文件，日志才会留在 gateway.log。
	if iosLogFile == nil {
		logPath := filepath.Join(dataDir, "gateway.log")
		if st, err := os.Stat(logPath); err == nil && st.Size() > 5<<20 {
			_ = os.Rename(logPath, logPath+".1")
		}
		if f, err := os.OpenFile(logPath, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o600); err == nil {
			iosLogFile = f
			os.Stderr = f
			log.SetOutput(f)
		}
	}

	cfgPath := filepath.Join(dataDir, "config.json")
	if _, err := os.Stat(cfgPath); os.IsNotExist(err) {
		if _, werr := WriteDefault(cfgPath); werr != nil {
			return fmt.Errorf("写入默认配置失败：%w", werr)
		}
	}
	cfg, err := Load(cfgPath)
	if err != nil {
		return fmt.Errorf("加载配置失败：%w", err)
	}
	// App 沙盒内固定用绝对路径：配置里缺省是相对路径（./auths、./data/state.json）。
	if !filepath.IsAbs(cfg.AuthDir) {
		cfg.AuthDir = filepath.Join(dataDir, "auths")
	}
	if !filepath.IsAbs(cfg.StateFile) {
		cfg.StateFile = filepath.Join(dataDir, "data", "state.json")
	}
	cfg.Listen = listen
	if apiKey != "" {
		cfg.APIKey = apiKey
	}
	// 沙盒内一键更新不可用（没有可 exec 的新可执行文件），关掉更新检查以免面板提示。
	cfg.Panel.UpdateCheck = false
	// 把解析后的沙盒绝对路径与监听地址写回 config.json：面板「配置」页与下次启动看到的是同一份。
	// 监听地址以 App 设置页为准（启动时传入），面板配置页改的 listen 会在下次启动被覆盖。
	persistSandboxConfig(cfgPath, dataDir, listen)

	debuglog.Set(cfg.Debug)

	// 先占端口：端口被占时直接返回，不启动调度器。
	ln, err := net.Listen("tcp", cfg.Listen)
	if err != nil {
		return fmt.Errorf("监听失败：%w", err)
	}

	upd := selfupdate.Launch(filepath.Dir(cfg.StateFile), appVersion)
	up := upstream.New()
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})

	iosMu.Lock()
	iosDataDir = dataDir
	iosAddr = cfg.Listen
	iosAPIKey = cfg.APIKey
	iosStarted = time.Now()
	iosErr = ""
	iosStopping = false
	iosStarting = false
	iosCancel = cancel
	iosDone = done
	iosMu.Unlock()
	started = true

	go func() {
		defer close(done)
		_, rerr := run(ctx, cfg, cfgPath, upd, up, ln)
		iosMu.Lock()
		defer iosMu.Unlock()
		if rerr != nil {
			iosErr = rerr.Error()
			// run 提前返回时监听可能还没被 srv.Shutdown 关闭，补一刀释放端口。
			_ = ln.Close()
		}
		// 运行协程退出（正常停机或运行出错）：清掉运行态，允许再次 WbStart。
		if iosDone == done {
			iosCancel = nil
			iosDone = nil
			iosAddr = ""
			iosStopping = false
		}
	}()
	return nil
}

func iosStop() error {
	iosMu.Lock()
	cancel, done := iosCancel, iosDone
	if cancel == nil {
		starting := iosStarting
		iosMu.Unlock()
		if starting {
			return fmt.Errorf("网关正在启动，请稍后再停止")
		}
		return nil
	}
	iosStopping = true
	iosMu.Unlock()
	cancel()
	select {
	case <-done:
	case <-time.After(8 * time.Second):
		iosMu.Lock()
		iosStopping = false
		iosMu.Unlock()
		return fmt.Errorf("停止超时（8 秒），网关仍在收尾")
	}
	iosMu.Lock()
	if iosDone == done {
		iosCancel = nil
		iosDone = nil
		iosAddr = ""
	}
	iosStopping = false
	iosMu.Unlock()
	return nil
}

// persistSandboxConfig 把沙盒绝对路径与监听地址回写到 config.json（只改这几个键，其余原样保留）。
// 失败静默忽略：内存里的 cfg 已经生效，下次启动会再写一次。
func persistSandboxConfig(cfgPath, dataDir, listen string) {
	raw, err := os.ReadFile(cfgPath)
	if err != nil {
		return
	}
	var m map[string]any
	if err := json.Unmarshal(raw, &m); err != nil {
		return
	}
	m["auth_dir"] = filepath.Join(dataDir, "auths")
	m["state_file"] = filepath.Join(dataDir, "data", "state.json")
	m["listen"] = listen
	if out, err := json.MarshalIndent(m, "", "  "); err == nil {
		_ = os.WriteFile(cfgPath, out, 0o600)
	}
}

// iosStatusJSON 状态快照：Swift 侧解码用。
// 锁内只拷贝字段；读 config.json 取实时 api_key 放在锁外，避免持锁做文件 I/O。
func iosStatusJSON() string {
	iosMu.Lock()
	stopping := iosStopping
	starting := iosStarting
	addr := iosAddr
	dataDir := iosDataDir
	apiKey := iosAPIKey
	errMsg := iosErr
	running := iosCancel != nil && !iosStopping
	uptime := 0
	if iosCancel != nil {
		uptime = int(time.Since(iosStarted).Seconds())
	}
	iosMu.Unlock()

	// api_key 以 config.json 为准：面板/设置页会热改它，启动时记下的 iosAPIKey 可能已过期。
	if dataDir != "" {
		if live, ok := readAPIKey(dataDir); ok {
			apiKey = live
		}
	}

	st := map[string]any{
		"running":  running,
		"starting": starting,
		"stopping": stopping,
		"addr":     addr,
		"data_dir": dataDir,
		"api_key":  apiKey,
		"error":    errMsg,
		"version":  appVersion,
	}
	if uptime > 0 {
		st["uptime"] = uptime
	}
	b, err := json.Marshal(st)
	if err != nil {
		return `{"running":false}`
	}
	return string(b)
}

// readAPIKey 读 dataDir/config.json 里当前的 api_key（面板热改后会落盘）。
func readAPIKey(dataDir string) (string, bool) {
	raw, err := os.ReadFile(filepath.Join(dataDir, "config.json"))
	if err != nil {
		return "", false
	}
	var m struct {
		APIKey string `json:"api_key"`
	}
	if err := json.Unmarshal(raw, &m); err != nil {
		return "", false
	}
	return m.APIKey, true
}

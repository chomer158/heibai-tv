package core

import (
	"bytes"
	"compress/zlib"
	"crypto/sha256"
	"embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"slices"
	"sort"
	"strconv"
	"strings"
)

const bundledRemovedFile = ".bundled-removed.json"

// bundledEntryCompressed 是发布包里内置模块入口的压缩文件名。构建脚本把
// main.js 压缩成 main.js.z 再嵌入，避免模块源码明文躺在 libduanju_core.so
// 里被 strings 直接抄走；开发构建仍读明文 main.js。
const bundledEntryCompressed = "main.js.z"

//go:embed all:bundled
var embeddedModules embed.FS

var bundledModules = func() fs.FS {
	modules, err := fs.Sub(embeddedModules, "bundled")
	if err != nil {
		panic(err)
	}
	return modules
}()

type bundledModule struct {
	manifest ModuleManifest
	raw      []byte
	code     []byte
}

func readBundledModules() (map[string]bundledModule, []error) {
	entries, err := fs.ReadDir(bundledModules, ".")
	if err != nil {
		return nil, []error{err}
	}
	modules := map[string]bundledModule{}
	var failures []error
	for _, entry := range entries {
		if !entry.IsDir() {
			continue
		}
		id := entry.Name()
		raw, err := fs.ReadFile(bundledModules, path.Join(id, moduleManifest))
		if err != nil {
			failures = append(failures, err)
			continue
		}
		code, err := readBundledEntry(path.Join(id, moduleEntry), path.Join(id, bundledEntryCompressed))
		if err != nil {
			failures = append(failures, err)
			continue
		}
		var manifest ModuleManifest
		if err := json.Unmarshal(raw, &manifest); err != nil || manifest.ID != id || !moduleIDPattern.MatchString(id) {
			failures = append(failures, errors.New("内置模块 "+id+" 的清单无效"))
			continue
		}
		if manifest.SHA256 != "" {
			sum := sha256.Sum256(code)
			if !strings.EqualFold(hex.EncodeToString(sum[:]), manifest.SHA256) {
				failures = append(failures, errors.New("内置模块 "+id+" 内容校验失败"))
				continue
			}
		}
		modules[id] = bundledModule{manifest: manifest, raw: raw, code: code}
	}
	return modules, failures
}

// readBundledEntry 优先读压缩后的模块入口，没有就回退明文，兼容开发构建与旧包。
func readBundledEntry(plainPath, compressedPath string) ([]byte, error) {
	compressed, err := fs.ReadFile(bundledModules, compressedPath)
	if err != nil {
		return fs.ReadFile(bundledModules, plainPath)
	}
	reader, err := zlib.NewReader(bytes.NewReader(compressed))
	if err != nil {
		return nil, err
	}
	defer reader.Close()
	return io.ReadAll(reader)
}

func isBundledModule(id string) bool {
	info, err := fs.Stat(bundledModules, id)
	return err == nil && info.IsDir()
}

func (d *Downloader) installBundledModulesLocked() {
	modules, failures := readBundledModules()
	for _, err := range failures {
		d.recordModuleFailure("", err)
	}
	removed := d.removedBundledModules()
	for id, module := range modules {
		if installed, err := readModule(filepath.Join(d.moduleRoot(), id)); err == nil &&
			!newerModuleVersion(module.manifest.Version, installed.manifest.Version) {
			continue
		}
		// 用户删过的模块：老记录没版本号的，当这次要重装一遍。
		if version, gone := removed[id]; gone && version != "" && !newerModuleVersion(module.manifest.Version, version) {
			continue
		}
		if err := d.writeModuleLocked(id, module.raw, module.code); err != nil {
			d.recordModuleFailure(id, err)
		}
	}
}

func (d *Downloader) removedBundledModules() map[string]string {
	removed := map[string]string{}
	raw, err := os.ReadFile(filepath.Join(d.moduleRoot(), bundledRemovedFile))
	if err != nil {
		return removed
	}
	// 新格式：{id: 删除时的版本}。老格式是 []string，按「没有版本」处理。
	var versions map[string]string
	if json.Unmarshal(raw, &versions) == nil && versions != nil {
		for id, version := range versions {
			removed[id] = version
		}
		return removed
	}
	var ids []string
	if json.Unmarshal(raw, &ids) == nil {
		for _, id := range ids {
			removed[id] = ""
		}
	}
	return removed
}

func (d *Downloader) markBundledRemoved(id string, removed bool) error {
	set := d.removedBundledModules()
	if !isBundledModule(id) {
		return nil
	}
	if _, exists := set[id]; exists == removed {
		return nil
	}
	if removed {
		version := ""
		if installed, err := readModule(filepath.Join(d.moduleRoot(), id)); err == nil {
			version = installed.manifest.Version
		}
		set[id] = version
	} else {
		delete(set, id)
	}
	raw, err := json.Marshal(set)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(d.moduleRoot(), 0o700); err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(d.moduleRoot(), bundledRemovedFile), raw, 0o600)
}

func newerModuleVersion(candidate, current string) bool {
	parse := func(version string) []int {
		parts := strings.Split(version, ".")
		if len(parts) != 3 {
			return nil
		}
		numbers := make([]int, 3)
		for index, part := range parts {
			number, err := strconv.Atoi(part)
			if err != nil || number < 0 {
				return nil
			}
			numbers[index] = number
		}
		return numbers
	}
	next, installed := parse(candidate), parse(current)
	return next != nil && installed != nil && slices.Compare(next, installed) > 0
}

func bundledIndexEntries() []moduleIndexEntry {
	modules, _ := readBundledModules()
	entries := make([]moduleIndexEntry, 0, len(modules))
	for _, module := range modules {
		entries = append(entries, moduleIndexEntry{ID: module.manifest.ID, Name: module.manifest.Name, Version: module.manifest.Version,
			Description: module.manifest.Description, API: module.manifest.API, Adult: *module.manifest.Adult, Bundled: true})
	}
	sort.Slice(entries, func(a, b int) bool { return entries[a].ID < entries[b].ID })
	return entries
}

//go:build client

package main

import (
	"archive/zip"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

const distribution = "https://remote.sudzekai.ru/api/updates/v1/"

func rejectRedirect(*http.Request, []*http.Request) error {
	return errors.New("unexpected update redirect")
}

var client = http.Client{Timeout: 10 * time.Minute, CheckRedirect: rejectRedirect}

func fetch(url string, dst io.Writer, limit int64) error {
	req, err := http.NewRequest("GET", url, nil)
	if err != nil {
		return err
	}
	req.Header.Set("User-Agent", "Remote-Windows-Updater")
	res, err := client.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode != 200 {
		return errors.New(res.Status)
	}
	n, err := io.Copy(dst, io.LimitReader(res.Body, limit+1))
	if n > limit {
		return errors.New("size exceeded")
	}
	return err
}

func latest() (Release, error) {
	var b strings.Builder
	if err := fetch(distribution+"latest", &b, 8192); err != nil {
		return Release{}, err
	}
	return decode([]byte(b.String()))
}
func download(r Release) error {
	f, err := os.OpenFile(bundle, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if err != nil {
		return err
	}
	err = fetch(distribution+"windows-x64/"+r.Version, f, r.Size)
	if e := f.Close(); err == nil {
		err = e
	}
	if err != nil {
		return err
	}
	return r.check(bundle)
}
func unpack(path, dir string) error {
	z, err := zip.OpenReader(path)
	if err != nil {
		return err
	}
	defer z.Close()
	var size uint64
	for _, f := range z.File {
		if f.FileInfo().IsDir() {
			continue
		}
		rel, ok := strings.CutPrefix(f.Name, "Remote-Windows-x64/")
		name, err := filepath.Localize(rel)
		size += f.UncompressedSize64
		if !ok || err != nil || !filepath.IsLocal(name) || strings.EqualFold(strings.Split(rel, "/")[0], "Data") || !f.Mode().IsRegular() || size > 1<<30 {
			return errors.New("invalid package path")
		}
		dst := filepath.Join(dir, name)
		if err = os.MkdirAll(filepath.Dir(dst), 0755); err != nil {
			return err
		}
		in, err := f.Open()
		if err != nil {
			return err
		}
		out, err := os.OpenFile(dst, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0644)
		if err != nil {
			in.Close()
			return err
		}
		_, err = io.Copy(out, in)
		in.Close()
		if e := out.Close(); err == nil {
			err = e
		}
		if err != nil {
			return err
		}
	}
	for _, file := range []string{"Remote.exe", "RemoteUpdate.exe"} {
		if st, err := os.Stat(filepath.Join(dir, file)); err != nil || !st.Mode().IsRegular() {
			return errors.New("missing binary")
		}
	}
	return nil
}

// Only replace shipped files. Roll back in reverse order if Windows locks any file.
func replace(root, stage, backup string, start func() error) (err error) {
	var changed []string
	defer func() {
		if err == nil {
			return
		}
		for i := len(changed) - 1; i >= 0; i-- {
			name := changed[i]
			dst := filepath.Join(root, name)
			old := filepath.Join(backup, name)
			os.Remove(dst)
			if _, e := os.Stat(old); e == nil {
				os.Rename(old, dst)
			}
		}
	}()
	err = filepath.WalkDir(stage, func(p string, d os.DirEntry, e error) error {
		if e != nil {
			return e
		}
		name, e := filepath.Rel(stage, p)
		if e != nil {
			return e
		}
		if name == "." {
			return nil
		}
		dst := filepath.Join(root, name)
		info, e := os.Lstat(dst)
		if e != nil && !os.IsNotExist(e) {
			return e
		}
		if info != nil && (!info.IsDir() && !info.Mode().IsRegular() || info.IsDir() != d.IsDir()) {
			return errors.New("unexpected target")
		}
		if d.IsDir() {
			return os.MkdirAll(dst, 0755)
		}
		if info != nil {
			old := filepath.Join(backup, name)
			if e = os.MkdirAll(filepath.Dir(old), 0755); e != nil {
				return e
			}
			if e = os.Rename(dst, old); e != nil {
				return e
			}
		}
		changed = append(changed, name)
		return os.Rename(p, dst)
	})
	if err == nil {
		err = start()
	}
	return err
}
func apply(root, id, version string) error {
	pid, e := strconv.ParseUint(id, 10, 32)
	if e != nil {
		return e
	}
	h, e := syscall.OpenProcess(syscall.SYNCHRONIZE, false, uint32(pid))
	if e == nil {
		defer syscall.CloseHandle(h)
		status, e := syscall.WaitForSingleObject(h, 60000)
		if e != nil || status != 0 {
			return errors.New("client still running")
		}
	} else if e != syscall.Errno(87) {
		return e
	}
	launch := func() error {
		cmd := exec.Command(filepath.Join(root, "Remote.exe"))
		cmd.Dir = root
		return cmd.Start()
	}
	defer os.Remove(bundle)
	data, e := os.ReadFile("signed.json")
	if e != nil {
		return e
	}
	r, e := decode(data)
	if e != nil || r.Version != version {
		return errors.New("invalid version")
	}
	if e = r.check(bundle); e != nil {
		return e
	}
	tmp, e := os.MkdirTemp(root, ".install-")
	if e != nil {
		return e
	}
	stage := filepath.Join(tmp, "new")
	if e = unpack(bundle, stage); e != nil {
		os.RemoveAll(tmp)
		return e
	}
	if e = replace(root, stage, filepath.Join(tmp, "old"), launch); e != nil {
		return e
	}
	os.RemoveAll(tmp)
	return nil
}
func run(a []string) error {
	if len(a) == 5 && a[1] == "apply" {
		return apply(a[2], a[3], a[4])
	}
	if len(a) < 3 {
		return errors.New("usage")
	}
	if a[1] == "check" {
		client.Timeout = 20 * time.Second
	}
	r, e := latest()
	if e != nil {
		return e
	}
	if a[1] == "check" {
		if newer(r.Version, a[2]) {
			fmt.Print(r.Version + "\n" + r.Notes)
		}
		return nil
	}
	if len(a) != 4 || a[1] != "prepare" || !newer(r.Version, a[2]) || r.Version != a[3] {
		return errors.New("version changed")
	}
	if e = download(r); e != nil {
		return e
	}
	data, e := json.Marshal(r)
	if e != nil {
		return e
	}
	return os.WriteFile("signed.json", data, 0600)
}
func main() {
	if e := run(os.Args); e != nil {
		if len(os.Args) > 1 && os.Args[1] == "apply" {
			msg, _ := syscall.UTF16PtrFromString("Не удалось обновить Remote. Закройте другие копии и повторите попытку.\n" + e.Error())
			title, _ := syscall.UTF16PtrFromString("Remote")
			syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW").Call(0, uintptr(unsafe.Pointer(msg)), uintptr(unsafe.Pointer(title)), 16)
		}
		fmt.Fprintln(os.Stderr, e)
		os.Exit(1)
	}
}

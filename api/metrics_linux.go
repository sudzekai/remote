package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
)

func readStats(path string) string { b, _ := os.ReadFile(path); return strings.TrimSpace(string(b)) }
func metric(s string) float64      { v, _ := strconv.ParseFloat(s, 64); return v }
func procKB(path, field string) float64 {
	for _, line := range strings.Split(readStats(path), "\n") {
		f := strings.Fields(line)
		if len(f) > 1 && f[0] == field+":" {
			return metric(f[1]) / 1024
		}
	}
	return -1
}

type sample struct {
	at                           time.Time
	total, idle, process, rx, tx float64
}

func measure() sample {
	v := sample{at: time.Now()}
	cpu := strings.Fields(strings.SplitN(readStats("/proc/stat"), "\n", 2)[0])
	if len(cpu) > 5 {
		for _, n := range cpu[1:min(9, len(cpu))] {
			v.total += metric(n)
		}
		v.idle = metric(cpu[4]) + metric(cpu[5])
	}
	var u syscall.Rusage
	if syscall.Getrusage(syscall.RUSAGE_SELF, &u) == nil {
		v.process = float64(u.Utime.Nano()+u.Stime.Nano()) / 1e9
	}
	for _, line := range strings.Split(readStats("/proc/net/dev"), "\n") {
		f := strings.Fields(line)
		if len(f) >= 17 && strings.HasSuffix(f[0], ":") && f[0] != "lo:" {
			v.rx += metric(f[1])
			v.tx += metric(f[9])
		}
	}
	return v
}

var sampleMu sync.Mutex
var stats M

func statsView() M { sampleMu.Lock(); defer sampleMu.Unlock(); return stats }
func monitor() {
	prev := measure()
	for {
		time.Sleep(2 * time.Second)
		v := measure()
		seconds := v.at.Sub(prev.at).Seconds()
		m := M{"time": v.at.UnixMilli(), "cores": runtime.NumCPU(), "apiCPU": 100 * (v.process - prev.process) / seconds, "rss": procKB("/proc/self/status", "VmRSS"), "rx": max(0, (v.rx-prev.rx)/seconds/1024), "tx": max(0, (v.tx-prev.tx)/seconds/1024)}
		if v.total > prev.total {
			m["cpu"] = max(0., 100*(1-(v.idle-prev.idle)/(v.total-prev.total)))
		}
		mem, avail := procKB("/proc/meminfo", "MemTotal"), procKB("/proc/meminfo", "MemAvailable")
		if mem > 0 && avail >= 0 {
			m["mem"] = mem
			m["used"] = mem - avail
		}
		load := strings.Fields(readStats("/proc/loadavg"))
		if len(load) >= 3 {
			m["load"] = strings.Join(load[:3], "   ")
		}
		var fs syscall.Statfs_t
		if syscall.Statfs(".", &fs) == nil {
			m["free"] = float64(fs.Bavail) * float64(fs.Bsize) / (1 << 30)
			m["disk"] = float64(fs.Blocks-fs.Bfree) * float64(fs.Bsize) / (1 << 30)
		}
		sensors := []M{}
		for _, pattern := range []string{"/sys/class/thermal/thermal_zone*/temp", "/sys/class/hwmon/hwmon*/temp*_input"} {
			paths, _ := filepath.Glob(pattern)
			for _, path := range paths {
				temp, err := strconv.ParseFloat(readStats(path), 64)
				if err != nil || !(temp >= -50000 && temp <= 200000) {
					continue
				}
				dir := filepath.Dir(path)
				label := readStats(dir + "/type")
				if label == "" {
					label = readStats(dir+"/name") + " " + readStats(strings.TrimSuffix(path, "_input")+"_label")
				}
				sensors = append(sensors, M{"label": strings.TrimSpace(label), "value": temp / 1000})
			}
		}
		m["sensors"] = sensors
		sampleMu.Lock()
		stats = m
		sampleMu.Unlock()
		prev = v
	}
}

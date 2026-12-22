package main

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
)

// machineInfo describes the machine of a measurement, as SPEC §9.2 asks the report to: processor
// model, physical cores and logical CPUs, SMT, maximum frequency, frequency governor and turbo,
// RAM, kernel and its mitigations, libc version, transparent huge pages. One "key=value" line each
// (results-*.machine), a value left out when the system does not say it (macOS: model only).
func machineInfo() string {
	var b strings.Builder
	add := func(k, v string) {
		if v = strings.TrimSpace(v); v != "" {
			fmt.Fprintf(&b, "%s=%s\n", k, v)
		}
	}
	add("model", cpuModel())
	cores, cpus := map[string]bool{}, 0
	for l := range strings.Lines(output("lscpu", "-p=CPU,CORE,SOCKET")) {
		if f := strings.Split(strings.TrimSpace(l), ","); len(f) == 3 && !strings.HasPrefix(l, "#") {
			cpus++
			cores[f[2]+"/"+f[1]] = true
		}
	}
	if cpus > 0 {
		add("cores", strconv.Itoa(len(cores)))
		add("cpus", strconv.Itoa(cpus))
	}
	switch strings.TrimSpace(readFile("/sys/devices/system/cpu/smt/active")) {
	case "1":
		add("smt", "on")
	case "0":
		add("smt", "off")
	}
	if khz, err := strconv.Atoi(strings.TrimSpace(readFile("/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq"))); err == nil {
		add("max_mhz", strconv.Itoa(khz/1000))
	}
	add("governor", readFile("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor"))
	if v := strings.TrimSpace(readFile("/sys/devices/system/cpu/intel_pstate/no_turbo")); v != "" {
		add("turbo", map[string]string{"0": "on", "1": "off"}[v])
	} else if v := strings.TrimSpace(readFile("/sys/devices/system/cpu/cpufreq/boost")); v != "" {
		add("turbo", map[string]string{"1": "on", "0": "off"}[v])
	}
	if m := regexp.MustCompile(`(?m)^MemTotal:\s+(\d+) kB`).FindStringSubmatch(readFile("/proc/meminfo")); m != nil {
		kb, _ := strconv.Atoi(m[1])
		add("ram_gib", strconv.FormatFloat(float64(kb)/(1<<20), 'f', 1, 64))
	}
	add("kernel", output("uname", "-r"))
	add("mitigations", mitigations())
	if l, _, _ := strings.Cut(output("ldd", "--version"), "\n"); strings.Contains(l, "libc") {
		f := strings.Fields(l)
		add("libc", "glibc "+f[len(f)-1])
	}
	if m := regexp.MustCompile(`\[(\w+)\]`).FindStringSubmatch(readFile("/sys/kernel/mm/transparent_hugepage/enabled")); m != nil {
		add("thp", m[1])
	}
	return b.String()
}

// mitigations sums up the kernel's mitigations of CPU vulnerabilities: the mitigations= option of
// its command line when given, else how many of the vulnerabilities it lists are mitigated.
func mitigations() string {
	for f := range strings.FieldsSeq(readFile("/proc/cmdline")) {
		if v, ok := strings.CutPrefix(f, "mitigations="); ok {
			return "mitigations=" + v
		}
	}
	files, _ := filepath.Glob("/sys/devices/system/cpu/vulnerabilities/*")
	if len(files) == 0 {
		return ""
	}
	var vulnerable []string
	for _, f := range files {
		if strings.HasPrefix(strings.TrimSpace(readFile(f)), "Vulnerable") {
			vulnerable = append(vulnerable, filepath.Base(f))
		}
	}
	if len(vulnerable) == 0 {
		return "par défaut, toutes actives"
	}
	return "par défaut, sans protection : " + strings.Join(vulnerable, ", ")
}

func readFile(path string) string {
	b, _ := os.ReadFile(path)
	return string(b)
}

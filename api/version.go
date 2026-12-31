package main

import (
	_ "embed"
	"regexp"
	"strings"
)

//go:embed VERSION
var versionFile string
var release = strings.TrimSpace(versionFile)
var versionPattern = regexp.MustCompile("^(0|[1-9][0-9]{0,5})[.](0|[1-9][0-9]{0,5})[.](0|[1-9][0-9]{0,5})$")

func compatible(client string) bool {
	if !versionPattern.MatchString(client) || !versionPattern.MatchString(release) {
		return false
	}
	if client == "2.12.0" {
		return false
	}
	return client[:strings.LastIndexByte(client, '.')] == release[:strings.LastIndexByte(release, '.')]
}

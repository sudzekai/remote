package main

import "encoding/json"

func (p *peer) handle(b []byte) {
	s := p.space
	if len(b) == 0 || s.db.Users[p.id].Banned {
		return
	}

	if b[0] != '{' {
		return
	}
	var q request
	if len(b) > 270000 || json.Unmarshal(b, &q) != nil {
		return
	}
	if !p.browser || q.allowBrowser() {
		p.handleRequest(q)
	}
}

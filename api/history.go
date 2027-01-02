package main

import (
	"strings"
	"unicode"
)

const pageSize = 40

func terms(text string) map[string]bool {
	out := map[string]bool{}
	for _, word := range strings.FieldsFunc(strings.ToLower(text), func(r rune) bool { return r != '_' && !unicode.IsLetter(r) && !unicode.IsNumber(r) }) {
		out[word] = true
	}
	return out
}
func historyPage(history []M, q request) M {
	rows := history
	sender := strings.TrimPrefix(strings.ToLower(strings.TrimSpace(q.Sender)), "@")
	words := terms(q.Query)
	if sender != "" || len(words) > 0 {
		rows = nil
		for _, m := range history {
			id, _ := m["id"].(string)
			name, _ := m["name"].(string)
			if sender != "" && !strings.EqualFold(id, sender) && !strings.EqualFold(name, sender) {
				continue
			}
			if len(words) == 0 {
				rows = append(rows, m)
				continue
			}
			text, _ := m["text"].(string)
			for _, f := range entries(m) {
				filename, _ := f["filename"].(string)
				text += " " + filename
			}
			found := terms(text)
			match := true
			for w := range words {
				if !found[w] {
					match = false
					break
				}
			}
			if match {
				rows = append(rows, m)
			}
		}
	}
	// Only the requested cursors matter. The common tail page reads no IDs.
	var index map[string]int
	if q.Before != "" || q.After != "" || q.Around != "" || q.Since != "" {
		index = make(map[string]int, 4)
		for i, m := range rows {
			if id, _ := m["mid"].(string); id != "" && (id == q.Before || id == q.After || id == q.Around || id == q.Since) {
				index[id] = i
			}
		}
	}
	end := len(rows)
	start := max(0, end-pageSize)
	mode := "replace"
	if i, ok := index[q.Before]; ok {
		end = i
		start = max(0, end-pageSize)
		mode = "before"
	} else if i, ok := index[q.After]; ok {
		start = i + 1
		end = min(len(rows), start+pageSize)
		mode = "after"
	} else if i, ok := index[q.Around]; ok {
		start = max(0, i-pageSize/2)
		end = min(len(rows), start+pageSize)
	} else if i, ok := index[q.Since]; ok && len(rows)-i <= pageSize+1 {
		start = i + 1
		mode = "delta"
	}
	page := M{"op": "historyPage", "seq": q.Seq, "mode": mode, "history": rows[start:end], "older": start > 0, "newer": end < len(rows), "total": len(rows)}
	if mode == "delta" {
		ids := []string{}
		for _, m := range rows {
			if id, _ := m["mid"].(string); id != "" {
				ids = append(ids, id)
			}
		}
		page["ids"] = ids
	}
	return page
}

package main

import (
	"strconv"
	"testing"
)

func TestHistoryPages(t *testing.T) {
	var rows []M
	for i := 0; i < 230; i++ {
		rows = append(rows, M{"mid": strconv.Itoa(i), "name": "Юлия", "id": "julia", "text": "Текст сообщения"})
	}
	rows[2]["attachments"] = []M{{"filename": "проект_42.docx"}}
	check := func(q request, mode string, count int, first string) {
		p := historyPage(rows, q)
		r := p["history"].([]M)
		if p["mode"] != mode || len(r) != count || count > 0 && r[0]["mid"] != first {
			t.Fatalf("%v: %s %d", q, p["mode"], len(r))
		}
	}
	check(request{}, "replace", 40, "190")
	check(request{Before: "190"}, "before", 40, "150")
	check(request{After: "189"}, "after", 40, "190")
	check(request{Since: "226"}, "delta", 3, "227")
	check(request{Since: "229"}, "delta", 0, "")
	check(request{Since: "20"}, "replace", 40, "190")
	check(request{Around: "70"}, "replace", 40, "50")
	check(request{Query: "ПРОЕКТ_42", Sender: "@JULIA"}, "replace", 1, "2")
	check(request{Query: "текст", Sender: "ЮЛИЯ", Before: "3"}, "before", 3, "0")
	check(request{Query: "текст", Sender: "someone"}, "replace", 0, "")
}

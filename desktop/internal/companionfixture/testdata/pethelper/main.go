// Test program: same inherited offer protocol and lifetime as the fixture
// desktop, but no window, so launcher behavior can be exercised on Linux.
package main

import (
	"bufio"
	"encoding/json"
	"io"
	"os"

	"github.com/wynxing/meow-focus/desktop/internal/companionfixture"
)

func main() {
	r := bufio.NewReaderSize(os.Stdin, companionfixture.MaxLine)
	line, e := companionfixture.ReadLine(r)
	if e != nil {
		os.Exit(1)
	}
	offer, e := companionfixture.ParseOffer(line)
	if e != nil {
		os.Exit(2)
	}
	c, e := offer.Client()
	if e != nil {
		os.Exit(3)
	}
	resp, e := c.Get(offer.URL + "/healthz")
	if e != nil {
		os.Exit(4)
	}
	var health map[string]string
	e = json.NewDecoder(resp.Body).Decode(&health)
	resp.Body.Close()
	if e != nil || resp.StatusCode != 200 || health["server_id"] != companionfixture.ServerID || health["companion_snapshot"] != "v1" {
		os.Exit(5)
	}
	if _, e = io.Copy(io.Discard, r); e != nil {
		os.Exit(6)
	}
}

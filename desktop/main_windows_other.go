//go:build windows && !amd64

package main

import "fmt"

func main() { fmt.Println("This prototype targets Windows AMD64 only.") }

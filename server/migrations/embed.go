package migrations

import "embed"

// Files embeds SQL schema and seed scripts in lexicographical execution order.
//
//go:embed *.sql
var Files embed.FS

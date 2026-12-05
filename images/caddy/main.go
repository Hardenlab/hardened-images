// Caddy with the standard modules only. Extra modules (e.g. a CrowdSec bouncer) would be added here with an import.
package main

import (
	caddycmd "github.com/caddyserver/caddy/v2/cmd"

	_ "github.com/caddyserver/caddy/v2/modules/standard"
)

func main() {
	caddycmd.Main()
}

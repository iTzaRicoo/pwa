// tpwa-httpd: minimale webserver voor de app-diensten van Toon op Afstand.
// Nodig omdat de BusyBox van de Toon (o.a. 1.27.2 op Toon 2) geen httpd heeft en lighttpd
// geen mod_cgi. Doet alleen: GET/HEAD /cgi-bin/<naam> (en /cgi-bin/cgi-bin/<naam> voor
// Tailscale serve) -> /bin/sh <docroot>/cgi-bin/<naam> als CGI. Verder niets: geen bestanden,
// geen mappen, geen andere methodes. Het token wordt door de CGI-scripts zelf gecontroleerd.
//
//	tpwa-httpd -p 8099 -h /mnt/data/toon-pwa/www8099
package main

import (
	"flag"
	"log"
	"net/http"
	"net/http/cgi"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"
)

var name = regexp.MustCompile(`^[a-z]{1,16}$`)

func main() {
	port := flag.String("p", "8099", "poort")
	root := flag.String("h", "/mnt/data/toon-pwa/www8099", "map met cgi-bin/")
	addr := flag.String("a", "", "adres (leeg = alle)")
	flag.Parse()
	dir, err := filepath.Abs(filepath.Join(*root, "cgi-bin"))
	if err != nil {
		log.Fatal(err)
	}
	slots := make(chan struct{}, 4) // de Toon is klein: hooguit 4 scripts tegelijk
	inherit := []string{"PATH", "TZ", "HOME"}
	for _, kv := range os.Environ() { // testomgeving en overrides (TPWA_*, TOON_LOCAL, BXT_BIN)
		k := strings.SplitN(kv, "=", 2)[0]
		if strings.HasPrefix(k, "TPWA_") || k == "TOON_LOCAL" || k == "BXT_BIN" || k == "BOILERVALUES" {
			inherit = append(inherit, k)
		}
	}
	h := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		p := strings.TrimPrefix(r.URL.Path, "/cgi-bin/")
		p = strings.TrimPrefix(p, "cgi-bin/")
		if p == r.URL.Path || !name.MatchString(p) {
			http.NotFound(w, r)
			return
		}
		script := filepath.Join(dir, p)
		if st, err := os.Stat(script); err != nil || !st.Mode().IsRegular() {
			http.NotFound(w, r)
			return
		}
		select {
		case slots <- struct{}{}:
			defer func() { <-slots }()
		case <-time.After(20 * time.Second):
			http.Error(w, "busy", http.StatusServiceUnavailable)
			return
		}
		(&cgi.Handler{Path: "/bin/sh", Args: []string{script}, Dir: dir, Root: "/cgi-bin/" + p,
			InheritEnv: inherit, Logger: log.New(os.Stderr, "cgi ", log.LstdFlags)}).ServeHTTP(w, r)
	})
	s := &http.Server{Addr: *addr + ":" + *port, Handler: h, ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout: 20 * time.Second, WriteTimeout: 10 * time.Minute, IdleTimeout: 60 * time.Second, MaxHeaderBytes: 16 << 10}
	log.Printf("tpwa-httpd op %s, scripts uit %s", s.Addr, dir)
	log.Fatal(s.ListenAndServe())
}

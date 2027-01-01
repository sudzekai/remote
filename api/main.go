package main

import (
	"encoding/json"
	"flag"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"regexp"
	"syscall"
	"time"

	w "github.com/pion/webrtc/v4"
	"remote/internal/rtc"
)

var (
	mappingOutput = flag.String("plan-accounts", "", "write unconfirmed account mapping and exit")
	migrationFile = flag.String("migrate-accounts", "", "confirmed mapping JSON, offline only")
	admin         = flag.String("admin", "admin", "server creator login")
	title         = flag.String("name", "Remote", "initial server name")
	listen        = flag.String("listen", "127.0.0.1:8782", "HTTP bind")
	engine        = flag.String("db", "sqlite", "sqlite or mysql")
	filename      = flag.String("sqlite", "remote.db", "SQLite database filename")
	mysqlDSN      = flag.String("mysql", "", "MySQL DSN, alternatively REMOTE_MYSQL_DSN")
	valid         = regexp.MustCompile("^[a-z0-9_.-]{3,32}$")
	slots         = make(chan struct{}, 4)
)

func main() {
	if len(os.Args) == 2 && os.Args[1] == "--crash-observer" {
		signal.Ignore(syscall.SIGTERM)
		observeCrash(os.Stdin)
		return
	}
	startObserver()
	udp := flag.String("rtc-listen", "0.0.0.0:8785", "WebRTC UDP4 listen address")
	public := flag.String("rtc-public-ip", os.Getenv("REMOTE_RTC_PUBLIC_IP"), "additional public IPv4 when behind NAT")
	flag.Parse()
	if *migrationFile != "" || *mappingOutput != "" {
		dsn := *filename
		if *engine == "mysql" {
			dsn = *mysqlDSN
			if dsn == "" {
				dsn = os.Getenv("REMOTE_MYSQL_DSN")
			}
		}
		if *mappingOutput != "" {
			if e := writePlan(*engine, dsn, *mappingOutput); e != nil {
				log.Fatal(e)
			}
			return
		}
		if e := runMigration(*engine, dsn, *migrationFile); e != nil {
			log.Fatal(e)
		}
		return
	}
	conn, err := net.ListenPacket("udp4", *udp)
	if err != nil {
		startupFailure(err)
	}
	muxUDP := w.NewICEUDPMux(nil, conn)
	defer muxUDP.Close()
	api, err := rtc.API(muxUDP, *public, false)
	if err != nil {
		startupFailure(err)
	}
	log.Printf("WebRTC SFU UDP %s", conn.LocalAddr())
	if !valid.MatchString(*admin) || !validName(*title) {
		startupFailure("invalid configuration")
	}
	dsn := *filename
	if *engine == "mysql" {
		dsn = *mysqlDSN
		if dsn == "" {
			dsn = os.Getenv("REMOTE_MYSQL_DSN")
		}
	}
	if e := events.init(); e != nil {
		startupFailure("Журнал недоступен")
	}
	go events.maintain()
	go monitor()
	events.record("system", "", "", "start", release)
	h, e := openStore(*engine, dsn)
	if e != nil {
		events.record("error", "", "", "storage", "ошибка инициализации")
		startupFailure(e)
	}
	defer h.sql.Close()
	if h.root == nil {
		startupFailure(" требуется миграция аккаунтов на копии базы, см. -migrate-accounts")
	}
	h.mediaAPI = api
	for _, s := range h.rooms {
		s.indexFiles()
	}
	go h.expire()
	go h.idleLoop()
	quit := make(chan os.Signal, 1)
	signal.Notify(quit, os.Interrupt, syscall.SIGTERM)
	go func() {
		<-quit
		h.mu.RLock()
		stopped := time.Now()
		for _, s := range h.rooms {
			s.mu.Lock()
			s.trackCalls(stopped, true)
			s.mu.Unlock()
		}
		h.mu.RUnlock()
		os.Exit(0)
	}()
	mux := http.NewServeMux()
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/" {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(M{"service": "Remote", "release": release, "version": 3})
	})
	mux.HandleFunc("/room", h.room)
	h.webRoutes(mux)
	startupFailure((&http.Server{Addr: *listen, Handler: mux, ReadHeaderTimeout: 5 * time.Second, IdleTimeout: 30 * time.Second}).ListenAndServe())
}

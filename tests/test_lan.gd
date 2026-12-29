extends Node
## Room codes and LAN discovery: codes round-trip for any address and port,
## typos and junk are refused, discovery packets from strangers are ignored,
## and a host is found over real UDP sockets on this machine.
##   godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_lan.gd

var tree: SceneTree
var fails := 0
var finished := false


func check(cond: bool, what: String) -> void:
	print(("  PASS " if cond else "  FAIL ") + what)
	if not cond:
		fails += 1


func wait(sec: float) -> void:
	await tree.create_timer(sec).timeout


func run(t: SceneTree) -> int:
	tree = t
	print("-- room codes")
	var code := LanDiscovery.room_code("192.168.0.10")
	check(code.length() == 9 and code[4] == "-", "a code for the usual port has 8 characters (%s)" % code)
	var back := LanDiscovery.parse_room_code(code)
	check(back.get("ip", "") == "192.168.0.10" and back.get("port", 0) == Net.DEFAULT_PORT, "and reads back as the address")
	var c2 := LanDiscovery.room_code("10.0.0.7", 30000)
	var b2 := LanDiscovery.parse_room_code(c2)
	check(c2.length() == 13 and b2.get("ip", "") == "10.0.0.7" and b2.get("port", 0) == 30000, "another port makes it 11 characters (%s)" % c2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var ok := true
	for i in 500:
		var ip := "%d.%d.%d.%d" % [rng.randi_range(0, 255), rng.randi_range(0, 255), rng.randi_range(0, 255), rng.randi_range(0, 255)]
		var port := Net.DEFAULT_PORT if i % 3 == 0 else rng.randi_range(1, 65535)
		var d := LanDiscovery.parse_room_code(LanDiscovery.room_code(ip, port))
		if d.get("ip", "") != ip or d.get("port", 0) != port:
			ok = false
			print("    round trip failed: %s:%d" % [ip, port])
			break
	check(ok, "500 random addresses and ports round-trip")
	check(LanDiscovery.parse_room_code(code.to_lower().replace("-", " ")).get("ip", "") == "192.168.0.10", "lower case and spaces are fine")
	var oi := code.replace("0", "O").replace("1", "I")
	check(LanDiscovery.parse_room_code(oi).get("ip", "") == "192.168.0.10", "O and I typed for 0 and 1 are read right")
	var caught := 0
	var tried := 0
	var plain := code.replace("-", "")
	for pos in plain.length():
		for ch in LanDiscovery.CODE_CHARS:
			if ch == plain[pos]:
				continue
			tried += 1
			var typo := plain.substr(0, pos) + ch + plain.substr(pos + 1)
			if LanDiscovery.parse_room_code(typo).is_empty():
				caught += 1
	check(caught == tried, "every single mistyped character is caught (%d of %d)" % [caught, tried])
	check(LanDiscovery.parse_room_code("").is_empty() and LanDiscovery.parse_room_code("ABC").is_empty()
		and LanDiscovery.parse_room_code("UUUU-UUUU").is_empty() and LanDiscovery.parse_room_code("192.168.0.10").is_empty(),
		"empty, short, invalid letters and IP addresses are not codes")
	check(LanDiscovery.room_code("300.1.1.1") == "" and LanDiscovery.room_code("::1") == "" and LanDiscovery.room_code("1.2.3") == "",
		"no code for something that is not an IPv4 address")

	print("-- packets from strangers")
	check(LanDiscovery.parse_answer("hello".to_utf8_buffer()).is_empty(), "random text ignored")
	check(LanDiscovery.parse_answer(("VW3D!{bad json").to_utf8_buffer()).is_empty(), "broken JSON ignored")
	check(LanDiscovery.parse_answer(("VW3D![1,2,3]").to_utf8_buffer()).is_empty(), "not an object: ignored")
	check(LanDiscovery.parse_answer(("VW3D!{\"i\":\"x\",\"p\":99999}").to_utf8_buffer()).is_empty(), "impossible port ignored")
	var big := PackedByteArray()
	big.resize(5000)
	big.fill(65)
	check(LanDiscovery.parse_answer(("VW3D!").to_utf8_buffer() + big).is_empty(), "oversized packet ignored")
	var g := LanDiscovery.parse_answer(("VW3D!{\"i\":\"abc\",\"p\":24680,\"w\":\"%s\",\"h\":\"Ana\",\"n\":1e9,\"m\":-5,\"v\":2}" % "M".repeat(200)).to_utf8_buffer())
	check(g.get("world", "").length() == 40 and g.get("players", 0) == 99 and g.get("max", 0) == 1, "long names cut, counts kept in range")

	print("-- discovery over UDP on this machine")
	var host := LanDiscovery.Host.new()
	host.info = {"v": Net.PROTOCOL, "i": "teste123", "w": "Mundo da Ana", "h": "Ana", "p": 24680, "n": 2, "m": 9, "g": "survival"}
	host.start()
	check(host.listening, "host listens for queries on UDP %d" % LanDiscovery.QUERY_PORT)
	# two browsers: the first takes the announcement port, the second cannot
	# and only hears answers to its own queries
	var browser := LanDiscovery.Browser.new()
	browser.start()
	var asker := LanDiscovery.Browser.new()
	asker.start()
	check(browser.hears_announcements and not asker.hears_announcements, "one browser listens for announcements, the other only asks")
	var found := {}
	var found2 := {}
	var waited := 0.0
	while (found.is_empty() or found2.is_empty()) and waited < 8.0:
		host.poll(0.05)
		browser.poll(0.05)
		asker.poll(0.05)
		for x in browser.list():
			if x["id"] == "teste123":
				found = x
		for x in asker.list():
			if x["id"] == "teste123":
				found2 = x
		await wait(0.05)
		waited += 0.05
	check(not found.is_empty(), "the browser finds the host (via %s)" % found.get("ip", "-"))
	check(found.get("world", "") == "Mundo da Ana" and found.get("host", "") == "Ana" and found.get("port", 0) == 24680
		and found.get("players", 0) == 2 and found.get("version", 0) == Net.PROTOCOL, "with the world, host, port and players")
	check(not found2.is_empty() and host.answered > 0, "a browser that cannot hear announcements finds it by asking (%d answers, via %s)" % [host.answered, found2.get("ip", "-")])
	asker.stop()
	var second := LanDiscovery.Host.new()
	second.info = {"v": Net.PROTOCOL, "i": "outro", "w": "Outro", "h": "Bia", "p": 24700, "n": 1, "m": 9, "g": "creative"}
	second.start()
	check(not second.listening, "a second host on the same machine cannot take the query port (it still announces)")
	second.stop()
	host.stop()
	waited = 0.0
	while not browser.list().is_empty() and waited < 10.0:
		browser.poll(0.1)
		await wait(0.1)
		waited += 0.1
	check(browser.list().is_empty(), "a host that closed disappears from the list (%.1f s)" % waited)
	browser.stop()

	print("-- reconnecting to a server that is gone")
	RenderingServer.render_loop_enabled = false
	Game.reconnect = {"address": "127.0.0.1", "port": 24697, "tries": 0, "max": 2}
	var menu = load("res://scenes/ui/main_menu.tscn").instantiate()
	tree.root.add_child(menu)
	var t0 := Time.get_ticks_msec()
	var saw_try := false
	while not Game.reconnect.is_empty() and Time.get_ticks_msec() - t0 < 60000:
		if menu._dialog != null and menu._dialog_cancels:
			saw_try = true
		await wait(0.2)
	var secs := (Time.get_ticks_msec() - t0) / 1000.0
	check(saw_try, "the menu shows that it is reconnecting")
	check(Game.reconnect.is_empty() and not Net.active, "after the last try it gives up (%.1f s for 2 tries)" % secs)
	var shown := ""
	if menu._dialog:
		for l in menu._dialog.find_children("*", "Label", true, false):
			shown += l.text + " "
	check(shown.contains("não foi possível voltar"), "and says so")
	Game.reconnect = {"address": "127.0.0.1", "port": 24697, "tries": 0, "max": 5}
	menu._reconnect_try()
	await wait(0.3)
	menu.back_pressed()
	await wait(0.3)
	check(Game.reconnect.is_empty() and not Net.active and menu._dialog == null, "Back (or Cancelar) stops reconnecting")
	menu.queue_free()
	await wait(0.5)
	finished = true
	return fails

class_name LanDiscovery
extends RefCounted
## Finding games on the local network without typing an address, and the
## room codes that stand for an address.
##
## A host answers every "who is there?" query on QUERY_PORT with a short
## description of its game, sent back to whoever asked, and also announces
## itself to ANNOUNCE_PORT every couple of seconds. A browser sends its
## queries as broadcasts (and to this machine) and listens for both the
## answers and the announcements, so a game is found when either side can
## receive broadcasts (some phones drop them; Android needs the
## CHANGE_WIFI_MULTICAST_STATE permission, which the export asks for).
##
## A room code is the host's IPv4 address (and its port, when it is not the
## usual one) written in 7 (or 10) letters and digits plus a check character,
## e.g. "5G0R-1KCF". Like the address it stands for, it only works on the
## same network: playing over the Internet needs the host's router to
## forward the port, or a relay server, which this game does not have.

const QUERY_PORT := 24681       # hosts listen here
const ANNOUNCE_PORT := 24682    # browsers listen here (when the port is free)
const QUERY := "VW3D?"
const ANSWER := "VW3D!"
const ANNOUNCE_EVERY := 2.0
const QUERY_EVERY := 1.5
const FORGET_AFTER := 7.0
const MAX_PACKET := 1024
const CODE_CHARS := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"   # Crockford base 32


## Where broadcasts go: everyone on this network segment, and each local
## network's .255 (home networks are nearly always /24).
static func broadcast_targets() -> PackedStringArray:
	var out := PackedStringArray(["255.255.255.255"])
	for a in Net.local_addresses():
		var q := a.split(".")
		if q.size() == 4:
			var b := "%s.%s.%s.255" % [q[0], q[1], q[2]]
			if not out.has(b):
				out.append(b)
	return out


# ------------------------------------------------------------------ room codes
## The room code for a host address, in groups of four: "5G0R-1KCF". Empty
## when the address is not an IPv4 address.
static func room_code(ip: String, port: int = Net.DEFAULT_PORT) -> String:
	var q := ip.strip_edges().split(".")
	if q.size() != 4 or port < 1 or port > 65535:
		return ""
	var bytes := PackedByteArray()
	for part in q:
		if not part.is_valid_int() or int(part) < 0 or int(part) > 255:
			return ""
		bytes.append(int(part))
	if port != Net.DEFAULT_PORT:
		bytes.append(port >> 8)
		bytes.append(port & 255)
	var acc := 0
	var nbits := 0
	var raw := ""
	for b in bytes:
		acc = (acc << 8) | b
		nbits += 8
		while nbits >= 5:
			nbits -= 5
			raw += CODE_CHARS[(acc >> nbits) & 31]
		acc &= (1 << nbits) - 1
	if nbits > 0:
		raw += CODE_CHARS[(acc << (5 - nbits)) & 31]
	raw += CODE_CHARS[_check(raw)]
	var out := ""
	for i in raw.length():
		if i > 0 and i % 4 == 0:
			out += "-"
		out += raw[i]
	return out


## The address a room code stands for, {"ip": ..., "port": ...}, or {} when
## the text is not a valid code. Case, spaces and dashes do not matter, and
## O, I and L are read as 0, 1 and 1.
static func parse_room_code(text: String) -> Dictionary:
	var raw := text.strip_edges().to_upper().replace("-", "").replace(" ", "")
	raw = raw.replace("O", "0").replace("I", "1").replace("L", "1")
	if raw.length() != 8 and raw.length() != 11:
		return {}
	for i in raw.length():
		if CODE_CHARS.find(raw[i]) < 0:
			return {}
	var body := raw.left(raw.length() - 1)
	if CODE_CHARS[_check(body)] != raw[raw.length() - 1]:
		return {}
	var acc := 0
	var nbits := 0
	var bytes := PackedByteArray()
	for i in body.length():
		acc = (acc << 5) | CODE_CHARS.find(body[i])
		nbits += 5
		if nbits >= 8:
			nbits -= 8
			bytes.append((acc >> nbits) & 255)
			acc &= (1 << nbits) - 1
	if acc != 0:   # the bits after the address are always zero
		return {}
	var port := Net.DEFAULT_PORT
	if bytes.size() == 6:
		port = (bytes[4] << 8) | bytes[5]
	elif bytes.size() != 4:
		return {}
	if port < 1:
		return {}
	return {"ip": "%d.%d.%d.%d" % [bytes[0], bytes[1], bytes[2], bytes[3]], "port": port}


## Check character: odd weights, so any single mistyped character is caught.
static func _check(raw: String) -> int:
	var sum := 0
	for i in raw.length():
		sum += CODE_CHARS.find(raw[i]) * (2 * i + 1)
	return sum % 32


## Parses an answer or announcement; {} when it is not one of ours.
static func parse_answer(pkt: PackedByteArray) -> Dictionary:
	if pkt.size() > MAX_PACKET:
		return {}
	var s := pkt.get_string_from_utf8()
	if not s.begins_with(ANSWER):
		return {}
	var json := JSON.new()   # an instance: junk from the network is not logged as an error
	if json.parse(s.substr(ANSWER.length())) != OK or not json.data is Dictionary:
		return {}
	var d: Dictionary = json.data
	var port := int(d.get("p", 0))
	var id := str(d.get("i", ""))
	if port < 1 or port > 65535 or id == "" or id.length() > 32:
		return {}
	return {"id": id, "port": port, "world": str(d.get("w", "")).left(40), "host": str(d.get("h", "")).left(16),
		"players": clampi(int(d.get("n", 1)), 0, 99), "max": clampi(int(d.get("m", 1)), 1, 99),
		"mode": str(d.get("g", "")).left(16), "version": int(d.get("v", 0))}


# ------------------------------------------------------------------ host side
## Run by the host while its server is open (Net polls it every frame).
class Host extends RefCounted:
	var info := {}               # what the answers say, kept up to date by Net
	var listening := false       # false when another host on this machine has the query port
	var answered := 0            # queries answered (for tests)
	var _listen := PacketPeerUDP.new()
	var _send := PacketPeerUDP.new()
	var _t := 0.0
	var _budget := 0
	var _budget_t := 0.0

	func start() -> void:
		_listen.set_broadcast_enabled(true)
		listening = _listen.bind(QUERY_PORT, "0.0.0.0") == OK
		_send.set_broadcast_enabled(true)
		_t = 0.0

	func stop() -> void:
		_listen.close()
		_send.close()
		listening = false

	func poll(delta: float) -> void:
		_budget_t += delta
		if _budget_t >= 1.0:
			_budget_t = 0.0
			_budget = 0
		while listening and _listen.get_available_packet_count() > 0:
			var pkt := _listen.get_packet()
			var ip := _listen.get_packet_ip()
			var port := _listen.get_packet_port()
			# answer queries only, and at most 30 a second
			if ip == "" or pkt.size() > 64 or not pkt.get_string_from_utf8().begins_with(QUERY) or _budget >= 30:
				continue
			_budget += 1
			if _listen.set_dest_address(ip, port) == OK and _listen.put_packet(packet()) == OK:
				answered += 1
		_t -= delta
		if _t <= 0.0:
			_t = ANNOUNCE_EVERY
			var pkt := packet()
			for a in LanDiscovery.broadcast_targets():
				if _send.set_dest_address(a, ANNOUNCE_PORT) == OK:
					_send.put_packet(pkt)

	func packet() -> PackedByteArray:
		return (ANSWER + JSON.stringify(info)).to_utf8_buffer()


# ------------------------------------------------------------------ browser side
## Run by the multiplayer screen to list the games it hears about.
class Browser extends RefCounted:
	var games := {}                    # host instance id -> game (see parse_answer) + ip, seen
	var hears_announcements := false   # false when ANNOUNCE_PORT is taken on this machine
	var _sock := PacketPeerUDP.new()
	var _t := 0.0
	var _clock := 0.0

	func start() -> void:
		_sock.set_broadcast_enabled(true)
		hears_announcements = _sock.bind(ANNOUNCE_PORT, "0.0.0.0") == OK
		if not hears_announcements:
			_sock = PacketPeerUDP.new()
			_sock.set_broadcast_enabled(true)
			_sock.bind(0, "0.0.0.0")   # answers to our queries still arrive
		_t = 0.0

	func stop() -> void:
		_sock.close()

	func poll(delta: float) -> void:
		_clock += delta
		_t -= delta
		if _t <= 0.0:
			_t = QUERY_EVERY
			var q := QUERY.to_utf8_buffer()
			var targets := LanDiscovery.broadcast_targets()
			targets.append("127.0.0.1")   # a game hosted on this device
			for a in targets:
				if _sock.set_dest_address(a, QUERY_PORT) == OK:
					_sock.put_packet(q)
		while _sock.get_available_packet_count() > 0:
			var pkt := _sock.get_packet()
			var ip := _sock.get_packet_ip()
			var g := LanDiscovery.parse_answer(pkt)
			if g.is_empty() or ip == "":
				continue
			var old: Dictionary = games.get(g["id"], {})
			# heard both here and over the network: this device's address works best
			if not old.is_empty() and old["ip"] == "127.0.0.1":
				ip = "127.0.0.1"
			g["ip"] = ip
			g["seen"] = _clock
			games[g["id"]] = g
		for k in games.keys():
			if _clock - float(games[k]["seen"]) > FORGET_AFTER:
				games.erase(k)

	func list() -> Array:
		var out: Array = games.values()
		out.sort_custom(func(a, b): return str(a["world"]) + str(a["host"]) < str(b["world"]) + str(b["host"]))
		return out

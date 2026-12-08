extends Node
## Finds RIFTLINE games on the same Wi-Fi / hotspot.
## The host broadcasts a tiny UDP packet every second; the join screen listens
## for them and lists the rooms. (Some phones filter broadcasts, so the menu also
## has a manual IP box.)

signal rooms_changed

const DISCOVERY_PORT := 24571
const MAGIC := "RIFTLINE1"

var rooms: Dictionary = {}   # ip -> {"name", "players", "port", "seen"}
var _sender: PacketPeerUDP
var _listener: PacketPeerUDP
var _info: Callable          # returns [room_name, players, port]
var _send_t: float = 0.0
var _clock: float = 0.0


func start_broadcast(info: Callable) -> void:
	stop()
	_info = info
	_sender = PacketPeerUDP.new()
	_sender.set_broadcast_enabled(true)
	_sender.set_dest_address("255.255.255.255", DISCOVERY_PORT)


func start_listen() -> void:
	stop()
	_listener = PacketPeerUDP.new()
	var err := _listener.bind(DISCOVERY_PORT, "0.0.0.0")
	if err != OK:
		push_warning("LAN discovery: could not listen on port %d (%d)" % [DISCOVERY_PORT, err])
		_listener = null


func stop() -> void:
	if _sender != null:
		_sender.close()
		_sender = null
	if _listener != null:
		_listener.close()
		_listener = null
	rooms.clear()


func _process(delta: float) -> void:
	_clock += delta
	if _sender != null and _info.is_valid():
		_send_t -= delta
		if _send_t <= 0.0:
			_send_t = 1.0
			var i: Array = _info.call()
			var msg := "%s|%s|%d|%d" % [MAGIC, String(i[0]).replace("|", " "), int(i[1]), int(i[2])]
			_sender.put_packet(msg.to_utf8_buffer())
	if _listener != null:
		var changed := false
		while _listener.get_available_packet_count() > 0:
			var data := _listener.get_packet()
			var ip := _listener.get_packet_ip()
			var parts := data.get_string_from_utf8().split("|")
			if parts.size() == 4 and parts[0] == MAGIC:
				if not rooms.has(ip):
					changed = true
				rooms[ip] = {"name": parts[1], "players": int(parts[2]), "port": int(parts[3]), "seen": _clock}
		for ip: String in rooms.keys():
			if _clock - float(rooms[ip]["seen"]) > 3.5:
				rooms.erase(ip)
				changed = true
		if changed:
			rooms_changed.emit()


static func local_ips() -> Array[String]:
	var out: Array[String] = []
	for a in IP.get_local_addresses():
		var ip := String(a)
		if ip.begins_with("192.168.") or ip.begins_with("10.") or (ip.begins_with("172.") and ip.split(".").size() == 4 and int(ip.split(".")[1]) >= 16 and int(ip.split(".")[1]) <= 31):
			out.append(ip)
	return out

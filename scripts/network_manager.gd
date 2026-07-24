extends Node

## ENet-based network manager. One host + up to 5 clients (6 total).

const PORT := 24545
const MAX_CLIENTS := 5 # + the host = 6 players total

const IMAGES_DIR := "res://Narrative/Images"

signal server_started
signal join_succeeded
signal join_failed
signal peers_changed(total: int)
signal image_received(texture: Texture2D)
signal image_dismissed

var _peer: ENetMultiplayerPeer

# --- connection ------------------------------------------------------------

func host() -> Error:
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_server(PORT, MAX_CLIENTS)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = _peer
	if not multiplayer.peer_connected.is_connected(_on_peer_connected):
		multiplayer.peer_connected.connect(_on_peer_connected)
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	server_started.emit()
	_broadcast_count()
	return OK

func join(ip: String) -> Error:
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(ip, PORT)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = _peer
	multiplayer.connected_to_server.connect(_on_connected, CONNECT_ONE_SHOT)
	multiplayer.connection_failed.connect(_on_conn_failed, CONNECT_ONE_SHOT)
	return OK

func is_host() -> bool:
	return multiplayer.has_multiplayer_peer() and multiplayer.is_server()

# --- server-side peer tracking ---------------------------

func _on_peer_connected(_id: int) -> void:
	_broadcast_count()

func _on_peer_disconnected(_id: int) -> void:
	_broadcast_count()

func _broadcast_count() -> void:
	# Only the server runs this.
	var total := multiplayer.get_peers().size() + 1
	_set_count.rpc(total)

@rpc("authority", "call_local", "reliable")
func _set_count(total: int) -> void:
	peers_changed.emit(total)

# --- client callbacks ------------------------------------------------------

func _on_connected() -> void:
	join_succeeded.emit()

func _on_conn_failed() -> void:
	multiplayer.multiplayer_peer = null
	join_failed.emit()

# --- image presenting (host -> clients only) -------------------------------

## Called on the host. Broadcasts the chosen image's filename to the clients.
func present_image(file_name: String) -> void:
	if not is_host():
		return
	_receive_image.rpc(file_name)

## Called on the host. Tells every client to slide the image back out.
func dismiss_image() -> void:
	if not is_host():
		return
	_dismiss_image.rpc()

@rpc("authority", "call_remote", "reliable")
func _dismiss_image() -> void:
	image_dismissed.emit()

@rpc("authority", "call_remote", "reliable")
func _receive_image(file_name: String) -> void:
	var path := "%s/%s" % [IMAGES_DIR, file_name.get_file()]
	var tex := load(path) as Texture2D
	if tex == null:
		push_warning("Net: could not load image '%s'" % path)
		return
	image_received.emit(tex)

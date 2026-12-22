class_name VillagePanel
extends VBoxContainer

var session: VillageSession
var address := LineEdit.new()
var nickname := LineEdit.new()
var number := LineEdit.new()
var entry := LineEdit.new()
var channel := OptionButton.new()
var connect_button: Button
var history := RichTextLabel.new()
var roster := Label.new()
var status := Label.new()
var party_row := HBoxContainer.new()
var chat_row := HBoxContainer.new()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for node: Node in [address, nickname, number, entry, channel, history, roster, status, party_row, chat_row]:
			if is_instance_valid(node) and node.get_parent() == null:
				node.free()

func _row(row: HBoxContainer) -> void:
	row.add_theme_constant_override("separation", 12)
	row.custom_minimum_size.y = 66
	add_child(row)

func _field(row: HBoxContainer, field: LineEdit, hint: String, limit: int) -> void:
	field.placeholder_text = hint
	field.max_length = limit
	field.size_flags_horizontal = SIZE_EXPAND_FILL
	field.add_theme_font_size_override("font_size", 25)
	row.add_child(field)

func _button(row: HBoxContainer, label: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size.x = 142
	b.add_theme_font_size_override("font_size", 25)
	b.focus_mode = FOCUS_NONE
	b.pressed.connect(callback)
	row.add_child(b)
	return b

func bind(net: VillageSession) -> void:
	session = net
	position = Vector2(52, 100)
	size = Vector2(1100, 600)
	add_theme_constant_override("separation", 16)
	var login := HBoxContainer.new()
	_row(login)
	_field(login, address, "服务器地址 ws:// 或 wss://", 256)
	address.text = str(ProjectSettings.get_setting("shanhe/village_url", "ws://localhost:7892"))
	address.size_flags_stretch_ratio = 2.0
	_field(login, nickname, "侠名（最多 16 字）", 16)
	connect_button = _button(login, "入村", _toggle)
	for label in [status, roster]:
		label.add_theme_font_size_override("font_size", 24)
		label.add_theme_color_override("font_color", UiTheme.GOLD_BRIGHT)
		label.clip_text = true
		add_child(label)
	_row(party_row)
	_button(party_row, "创建小队", session.party.bind(0, 0))
	_field(party_row, number, "填写同伴的队号", 10)
	_button(party_row, "加入", _join)
	_button(party_row, "离队", session.party.bind(2, 0))
	history.scroll_following = true
	history.size_flags_vertical = SIZE_EXPAND_FILL
	history.add_theme_font_size_override("normal_font_size", 24)
	add_child(history)
	_row(chat_row)
	channel.add_item("世界")
	channel.add_item("小队")
	channel.add_theme_font_size_override("font_size", 24)
	chat_row.add_child(channel)
	_field(chat_row, entry, "传书给同伴", 120)
	entry.text_submitted.connect(func(_text: String): _chat())
	_button(chat_row, "发送", _chat)
	session.status_changed.connect(_refresh_status)
	session.received.connect(_receive)
	session.roster_changed.connect(_refresh_roster)
	_refresh_status(session.status)
	_refresh_roster()
	_receive("同伴连接同一台服务器后即可相见。入村期间暂停单人剧情，离开后回到原地。")
	_receive("本机联调用默认地址，局域网请填写服主地址。游客身份仅在本次连接有效。")

func _toggle() -> void:
	if session.socket != null:
		session.leave()
	else:
		channel.select(0)
		history.clear()
		session.connect_guest(address.text, nickname.text)

func _join() -> void:
	var value := number.text.strip_edges()
	session.party(1, value.to_int() if value.is_valid_int() else 0)

func _chat() -> void:
	session.chat(entry.text, channel.selected == 1)
	entry.clear()

func _receive(line: String) -> void:
	history.add_text(line + "\n")
	while history.get_paragraph_count() > 81:
		history.remove_paragraph(0)

func _refresh_status(message: String) -> void:
	status.text = message
	address.editable = session.socket == null
	nickname.editable = address.editable
	connect_button.text = "入村" if address.editable else ("取消" if session.local_id == 0 else "离开")
	party_row.visible = session.local_id != 0
	chat_row.visible = party_row.visible
	_refresh_roster()

func _refresh_roster() -> void:
	var names: PackedStringArray = []
	for peer: RemoteHero in session.peers.values():
		names.append(("同队·" if peer.team != 0 and peer.team == session.party_id else "") + peer.nickname)
	roster.text = "在线 %d　%s　附近 %d　%s" % [session.online_count,
		"队号 #%d" % session.party_id if session.party_id else "未组队", names.size(), "、".join(names)]

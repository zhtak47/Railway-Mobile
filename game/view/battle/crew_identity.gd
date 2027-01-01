extends RefCounted

# Each column within a post is a permanent save ID. Keep artist and simulation order.
const NAMES := [
	["崔正浩", "高慧珍", "何国安"],
	["伊利亚", "马振东", "塔尼娅"],
	["罗曼", "维拉", "姜哲民"],
	["金恩实", "鲍里斯", "杜海山"]
]


static func shift_text(crew, roster, results := false) -> String:
	if crew.members.is_empty():
		return "原班组  ·  沿用旧车次的岗位专长" if not crew.roles.is_empty() else ""
	var names := PackedStringArray()
	for post in 4:
		var member: int = crew.members[post]
		var grade: int = crew.levels[post]
		var learned: int = roster.level_for(roster.member_xp[post*3+member]) if results else grade
		var increase := "→%d" % learned if learned > grade else ""
		names.append("%s Lv.%d%s" % [NAMES[post][member], grade, increase])
	return "  ·  ".join(names)

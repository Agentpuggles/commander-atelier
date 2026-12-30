extends SceneTree
## Writes Godot's own licence and those of the parts in it. godot --headless --script licences.gd -- <file>

func _init() -> void:
	var f := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	f.store_line("Godot Engine %s, https://godotengine.org\n\n%s\n\nParts of other projects in Godot\n" % [Engine.get_version_info().string, Engine.get_license_text()])
	for part in Engine.get_copyright_info():
		f.store_line(part.name)
		for p in part.parts:
			f.store_line("  Files: %s\n  Copyright: %s\n  Licence: %s" % [", ".join(p.files), "; ".join(p.copyright), p.license])
	var texts := Engine.get_license_info()
	for name in texts:
		f.store_line("\n==== %s ====\n%s" % [name, texts[name]])
	f.close()
	quit()

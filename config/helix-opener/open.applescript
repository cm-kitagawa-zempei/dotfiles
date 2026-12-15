on openInHelix(p)
	set d to do shell script "dirname " & quoted form of p
	tell application "Ghostty"
		activate
		set cfg to new surface configuration
		set command of cfg to "/bin/zsh -lic " & quoted form of ("exec hx " & quoted form of p)
		set initial working directory of cfg to d
		new window with configuration cfg
	end tell
end openInHelix

on open theFiles
	repeat with f in theFiles
		openInHelix(POSIX path of f)
	end repeat
end open

/world/New()
	..()
	outer:
		for(var/i in 1 to 3)
			for(var/j in 1 to 3)
				if(j == 2)
					continue outer
				world.log << "[i] [j]"
	world.log << "done"
	del(src)

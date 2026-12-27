/obj/o
var/obj/o/holder
/proc/fresh(i)
	var/mutable_appearance/MA = new()
	MA.icon_state = "f[i]"
	return MA
// both stations' add_overlay(): a shared /image copies the look, its .appearance goes on the atom
/proc/station_add(mutable_appearance/MA)
	var/static/image/bro = new()
	bro.appearance = MA
	var/list/built = list()
	built += bro.appearance
	holder.overlays |= built
/proc/t_1_add_only(i)
	var/mutable_appearance/A = fresh(i)
	station_add(A)
	fresh(i + 100000)
/proc/t_2_add_then_edit(i)
	var/mutable_appearance/A = fresh(i)
	station_add(A)
	A.pixel_x += 4
	fresh(i + 100000)
/proc/t_3_edit_then_add(i)
	var/mutable_appearance/A = fresh(i)
	A.pixel_x += 4
	station_add(A)
	fresh(i + 100000)
/proc/t_4_add_edit_add(i)
	var/mutable_appearance/A = fresh(i)
	station_add(A)
	A.pixel_x += 4
	station_add(A)
	fresh(i + 100000)
/world/New()
	holder = new(null)
	var/which = params["which"]
	var/wrong = 0
	for(var/i in 1 to 5000)
		call(text2path("/proc/t_[which]"))(i)
		for(var/a in holder.overlays)
			if(a:icon_state != "f[i]")
				wrong++
				break
		holder.overlays.Cut()
	world.log << "DONE wrong looks: [wrong] of 5000"
	del(src)

/// How strongly a linked portal's rim glows through the dark (0 to 255). Rims from tools/portal_gen/portal.py
#define PORTAL_GLOW_ALPHA 160

/obj/effect/portal
	vis_flags = VIS_HIDE
	var/obj/effect/portal_contents/vcontents
	var/see_through = TRUE

/obj/effect/portal/Initialize()
	// The window first: tg's Initialize() links the portal (link_portal(), null for a jaunt tunnel), and the link fills the window. Made
	// after, every jaunt tunnel threw on a null window and never opened, the jaunter gone (Bot Shift mfboss1 run8, 2026-12-09)
	if(see_through)
		vcontents = new
		vis_contents += vcontents
	. = ..()

/obj/effect/portal/Destroy()
	QDEL_NULL(vcontents)
	return ..()

/obj/effect/portal/link_portal(obj/effect/portal/newlink)
	. = ..()
	if(see_through && vcontents)
		if(newlink?.vcontents)
			icon = 'hippiestation/icons/effects/portal.dmi'
			set_emissive_glow(icon_state, alpha = PORTAL_GLOW_ALPHA) // the rim glows through the dark
			vcontents.vis_contents.Cut()
			newlink.vcontents.vis_contents.Cut()
			vcontents.vis_contents += get_turf(newlink)
			newlink.vcontents.vis_contents += get_turf(src)
			vcontents.setup_filters()
			newlink.vcontents.setup_filters()
		else
			vcontents.vis_contents.Cut()
			vcontents.filters = null
			icon = initial(icon)
			set_emissive_glow(null)

/obj/effect/portal/Move(atom/newloc, direct)
	. = ..()
	if(!see_through || !vcontents) // no window to show the other side in
		return
	if(linked?.vcontents)
		icon = 'hippiestation/icons/effects/portal.dmi'
		set_emissive_glow(icon_state, alpha = PORTAL_GLOW_ALPHA) // the rim glows through the dark
		vcontents.vis_contents.Cut()
		linked.vcontents.vis_contents.Cut()
		vcontents.vis_contents += get_turf(linked)
		linked.vcontents.vis_contents += get_turf(src)
		vcontents.setup_filters()
	else
		vcontents.vis_contents.Cut()
		vcontents.filters = null
		icon = initial(icon)
		set_emissive_glow(null)

/obj/effect/portal/anom
	see_through = FALSE

/obj/effect/portal_contents
	appearance_flags = KEEP_TOGETHER|TILE_BOUND|PIXEL_SCALE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	var/alpha_icon = 'hippiestation/icons/effects/portal.dmi'
	var/alpha_state = "portal_mask"

/obj/effect/portal_contents/proc/setup_filters()
	filters = null
	filters += filter(type="alpha", icon = icon(alpha_icon, alpha_state))
	filters += filter(type="blur", size = 1)
	filters += filter(type="ripple", size = 2, radius = 1, falloff = 1)
	animate(filters[3], time = 2.5 SECONDS, loop = -1, easing = LINEAR_EASING, radius = 16)

#undef PORTAL_GLOW_ALPHA

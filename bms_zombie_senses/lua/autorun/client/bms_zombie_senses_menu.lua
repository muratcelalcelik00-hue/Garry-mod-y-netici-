-- BMS Zombi Duyulari: Q menusu > Secenekler (Options) > Black Mesa > Zombi Duyulari
if not CLIENT then return end

hook.Add("PopulateToolMenu", "BMSZS_Menu", function()
	spawnmenu.AddToolMenuOption("Options", "Black Mesa", "bmszs_settings", "Zombi Duyulari", "", "", function(p)
		p:ClearControls()
		p:Help("Black Mesa zombileri sese, isiga ve kana gelir. Salgin yoneticisi gurultuden sonra zombi dalgasi gonderir.")
		p:CheckBox("Sistemi ac", "bmszs_enable")
		p:CheckBox("Butun VJ zombileri (kapaliysa sadece Black Mesa)", "bmszs_allzombies")
		p:NumSlider("Duyma mesafesi carpani", "bmszs_hearing", 0.25, 3, 2)

		p:Help("")
		p:Help("Neyi duyup gorsunler:")
		p:CheckBox("Silah sesi ve patlamalar", "bmszs_gunfire")
		p:CheckBox("Ciglik, aci ve olum sesleri", "bmszs_screams")
		p:CheckBox("Ayak sesi (comelen duyulmaz)", "bmszs_footsteps")
		p:CheckBox("Acik el feneri", "bmszs_flashlight")
		p:CheckBox("Firlatilan, kirilan esyalar ve kapilar", "bmszs_props")
		p:CheckBox("Kan izini takip etme", "bmszs_blood")

		p:Help("")
		p:Help("Davranislar:")
		p:CheckBox("Suru takibi", "bmszs_swarm")
		p:CheckBox("Kaybettigi avi arama, kapida bekleme", "bmszs_memory")

		p:Help("")
		p:Help("Salgin yoneticisi (Yonetici 3.0):")
		p:CheckBox("Salgin yoneticisini ac", "bmszs_director")
		local cb = p:ComboBox("Zorluk", "bmszs_director_mode")
		cb:AddChoice("Kolay: gerilim az yukselir, uzun dinlenme", 1)
		cb:AddChoice("Normal", 2)
		cb:AddChoice("Zor: sik ve yuksek gerilim", 3)
		cb:AddChoice("Kabus: kisa dinlenme, buyuk dalgalar", 4)
		p:Help("Zorluk hasari degistirmez; gerilimin ne kadar yukselecegini ve ne siklikla gelecegini degistirir.")
		p:NumSlider("Ayni anda en fazla zombi", "bmszs_director_max", 0, 40, 0)
		p:CheckBox("Zordaysan oldurdugun guvenlik/asker zombisinden saglik/mermi dusebilir", "bmszs_director_items")
		p:CheckBox("Zombiler kapali kapiyi zorlayip acar, patlamadan sonra elektrik kesilebilir", "bmszs_director_mapchanges")
		p:CheckBox("Her haritayi hatirla (dogma yerleri, kamp yerleri)", "bmszs_director_learn")
		p:Help("Navmesh olan haritalarda saklanacak yer daha iyi bulunur. Konsola 'nav_generate' yazarak haritaya navmesh olusturabilirsin (birkac dakika surer).")

		p:Help("")
		p:CheckBox("Hata ayiklama (developer 1 ile gurultuleri gosterir)", "bmszs_debug")
	end)
end)

hook.Add("AddToolMenuCategories", "BMSZS_Category", function()
	spawnmenu.AddToolCategory("Options", "Black Mesa", "Black Mesa")
end)

-- Yonetici 3.0 elektrik kesintisi: isik degisince golgeler yeniden yuklensin
net.Receive("bmszs_lights", function()
	timer.Create("bmszs_relight", 0.1, 1, function() render.RedownloadAllLightmaps(true) end)
end)

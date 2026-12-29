# Deadzone: Open World Survival

*The Forest* tarzında hayatta kalma, crafting ve blueprint inşa derinliğine sahip; **şehirler, köyler, yoğun ormanlar, otoban ağı ve özel loot mekânları (POI)** barındıran, çok sınıflı zombi sürüleriyle dolu açık dünya 3D mobil hayatta kalma oyunu.

## Teknik Özet
- **Motor:** Godot 4.8-stable (`Mobile` / Vulkan renderer, ETC2/ASTC VRAM sıkıştırma)
- **Hedef Çıktı:** Android `arm64-v8a` APK (GitHub Actions otomatik derleme + Artifact / `v*` Release)
- **Hedef Donanım:** Orta-üst sınıf mobil (~8 GB RAM, Exynos 2400 sınıfı)
- **Kamera:** FPS / TPS geçişli (`V` veya HUD butonu)
- **Savaş & İnşa:** Yakın dövüş + ateşli/menzilli silahlar + blueprint hayalet inşa sistemi
- **Bütçe:** **0 TL** — yalnızca doğrulanmış ücretsiz modeller ([`assets_manifest.json`](assets_manifest.json) & [`CREDITS.md`](CREDITS.md))
- **Doku Sınırı:** Maksimum **1K (`1024 px`)**

## Android APK Nasıl Alınır?
1. Repo sayfasındaki **Actions** sekmesini açın.
2. En son yeşil **Build Android Debug APK** çalışmasına girin.
3. **Artifacts** altından `DeadzoneSurvival-arm64-debug-apk` dosyasını indirin ve Android telefonunuza kurun.
4. `v*` etiketli sürümlerde APK ayrıca **Releases** sayfasında yayımlanır.

## Doğrulama ve Varlık Yardımcıları
```bash
# Manifest, CREDITS.md ve export_presets.cfg kontrolü
python3 tools/validate_manifest.py

# Manifest varlıklarını faz bazında listele
python3 tools/fetch_assets.py --list
python3 tools/fetch_assets.py --list --phase 2
```

> API anahtarları (`SKETCHFAB_API_TOKEN`, `POLY_PIZZA_API_KEY`) yalnızca yerel `.env` dosyasında tutulur; `.gitignore` nedeniyle repoya asla gönderilmez.

## Faz Takibi
- [x] **Faz 0:** Proje klasör ağacı, `.gitignore`, `assets_manifest.json`, `CREDITS.md`, dünya/biyom mimarisi ([`docs/WORLD_BIOME_ARCHITECTURE.md`](docs/WORLD_BIOME_ARCHITECTURE.md)), `project.godot`, `export_presets.cfg`, GitHub Actions APK CI ve temel boot APK doğrulaması.
- [x] **Faz 1:** Oyuncu karakteri (`CharacterBody3D`), FPS/TPS `CameraRig`, çoklu dokunmatik mobil HUD, stamina/fener ve orman test sahnesi (`v0.1.0-phase1`).
- [x] **Faz 1.5 — Görsel Polish:** Tek stil **Stylized Atmospheric Survival** (`v0.1.5-visual-polish`).
- [x] **Faz 1.6 — TPS & Doku Düzeltmesi (`v0.1.6-tps-polish`):** `Characters_Matt.glb` içindeki 10 silah mesh'i kaynaklı dev bozuk TPS mesh hatası kökten çözüldü (temiz 1:6 insan oranlı `Adventurer.glb`), **5 aktif paket (43 gerçek dosya) / 52 ph**, triplanar 1K `leafy_grass` zemin & `bark_brown_02` kabuk dokusu, sık 40–50 m çim, ağaç–kaya mesafe kilidi, Layer 6 çam dalı kamera koruması, mat/kirli uçak enkazı + çift duman, düz oturan kamp propları ve gündüz uyumlu fener.
- [x] **Faz 1.7 — Performans, TPS Rig & Polish (`v0.1.7-perf-and-rig`):** 50–60 FPS mobil optimizasyonu (MSAA kapatma, 1024px PCF3 gölge, 0.88× bilinear 3D ölçek, 3-tap zemin & 1-tap kabuk shader, 2D kare grid culling, azaltılmış flora/partikül yükü), prosedürel TPS eğilme/zıplama & elde fener, TPS'te gizlenen nişan noktası, yükseltilmiş çam alt dalları + geniş gövde çarpışması, yatık kaya oranları, görünür FPS sağ el, temiz kamp/enkaz propları, net asset sayacı, DC/Tris göstergesi ve Android safe-area sticky immersive.
- [x] **Faz 1.8 — Çoklu Dokunma & TPS Düzeltmesi (`v0.1.8-multitouch-and-tps-fix`):** Merkezi `InputEventScreenTouch`/`Drag` çoklu dokunma yönlendiricisi (joystick + kamera + tüm aksiyon butonları eş zamanlı), `BoneAttachment3D` `100×` ölçek hatası kaldırılarak gerçek boyutlu TPS sol el feneri + sağ el baltası, FPS/TPS el-kol-ten uyumu + koyu haki pantolon materyali, kalibre edilmiş çömelme/zıplama/vuruş pozları ve TPS kamera zemin koruması, gömülü uçak enkazı + 7 parçalı motor/gövde/kanat çarpışması, düz kamp propları ve net `Assets` sayacı.
- [x] **Faz 1.9 — Hata Düzeltme & Denetim (`v0.1.9-bugfix-and-audit`):** FPS balta vuruşunda kopan `sleeve`/`cuff` silindirleri kaldırılarak tek parça çıplak el+kısa bilek (`forearm_stub`) yapıldı ve kamera geçişlerinde `reset_viewmodel_poses()` ile vuruş zamanlayıcısı sıfırlandı; uçak/kamp dumanları `SHADING_MODE_PER_VERTEX` + gece koyu alfa tonuna alındı; TPS eğilme pozu ayak bilekleri kilitli asimetrik çömelmeye çevrildi ve sol el feneri dışa açık + ışıklı lens kapağıyla görünür hale getirildi.
- [x] **Faz 1.10 — Phase 1 Final Kilidi (`v0.1.10-phase1-gold`):** Kesintisiz açık ten FPS kol hiyerarşisi (`ShoulderPivot -> ForearmMesh -> WristHandMesh -> ToolSocket`, dirsek ekran dışı) ve çift yönlü `TPS <-> FPS` anında poz sıfırlama; Godot 4.3 `SkeletonModifier3D` (`SurvivorPoseModifier`) ile gerçek diz kırılmalı, ayak tabanları yere kilitli çömelme; diyagonal TPS balta kesme yayı (`≥ 0.34 m` kafa/omuz boşluğu) ve `BoneAttachment3D` üzerinde gerçek boyutlu (~23 cm) koyu metalik el feneri; kapalı çok parçalı uçak çarpışması (`AirlinerCollider`) + `SpringArm3D` küre/raycast anti-clip + gün saatine uyumlu gölgeli koyu duman (`SHADING_MODE_PER_PIXEL`, düşük alfa `0.24–0.32`); tüm toggle dokunmatik butonlarında 180 ms debounce ve `ev.pressed && !ev.canceled` kilidi.
- [x] **Faz 1.11 — Godot 4.8 & Kamera/Kol Düzeltmesi (`v0.1.11-godot48-fix`):** Motor, `project.godot`, `export_presets.cfg` ve GitHub Actions APK pipeline'ı **Godot 4.8-stable** sürümüne yükseltildi (`SDK 36`, `build-tools 36.1.0`, `editor_settings-4.8.tres`, `_process_modification_with_delta`, ve Godot 4.8 yerleşik `VirtualJoystick` sınıf çakışmasını çözen `DeadzoneJoystick` yeniden adlandırması); ters uzanan FPS ön kollar Euler zinciri yerine kamera önünde (`z ≤ -0.16`) ve bilekten aşağı/dışa/geriye bakan vektör hizalı silindirlerle yenilendi; TPS `MainCamera` yerel drift hatası temizlenip göğüs/omuz pivotu (`1.46 m` / `1.14 m`), `-24°..+16°` pitch kilidi ve zemin kıskacında `look_at()` dengelemesi eklendi.
- [ ] **Faz 2:** `32×32` chunk streaming, `MultiMesh` orman/otoban/şehir ve uçak enkazı.
- [ ] **Faz 3:** 3 katmanlı zombi sürüsü, yakın dövüş + ateşli silahlar, hayatta kalma, crafting ve inşa.
- [ ] **Faz 4:** Özel POI mekânları (Tier 1–4), bunker alt-sahneleri ve boss zombiler.
- [ ] **Faz 5:** Android profiling, ses, optimizasyon ve `v1.0.0` Release.

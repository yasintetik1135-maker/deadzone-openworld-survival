# Deadzone: Open World Survival

*The Forest* tarzında hayatta kalma, crafting ve blueprint inşa derinliğine sahip; **şehirler, köyler, yoğun ormanlar, otoban ağı ve özel loot mekânları (POI)** barındıran, çok sınıflı zombi sürüleriyle dolu açık dünya 3D mobil hayatta kalma oyunu.

## Teknik Özet
- **Motor:** Godot 4.3-stable (`Mobile` / Vulkan renderer, ETC2/ASTC VRAM sıkıştırma)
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
- [x] **Faz 1.5 — Görsel Polish:** Tek stil **Stylized Atmospheric Survival** (`v0.1.5-visual-polish`): insan oranlı Quaternius `Characters_Matt`, `Survival Pack` & `Stylized Nature` (`4 aktif / 52 ph`), prosedürel stylized arazi shader'ı, düzeltilmiş FPS eldivenli balta/mat fener, dumanlı uçak enkazı, PCF5 yumuşak gölgeler, okunaklı gece ay ışığı, ayrı `Etkileşim` butonu ve minimap.
- [ ] **Faz 2:** `32×32` chunk streaming, `MultiMesh` orman/otoban/şehir ve uçak enkazı.
- [ ] **Faz 3:** 3 katmanlı zombi sürüsü, yakın dövüş + ateşli silahlar, hayatta kalma, crafting ve inşa.
- [ ] **Faz 4:** Özel POI mekânları (Tier 1–4), bunker alt-sahneleri ve boss zombiler.
- [ ] **Faz 5:** Android profiling, ses, optimizasyon ve `v1.0.0` Release.

# Dünya, Biyom ve Teknik Mimari Planı — Deadzone: Open World Survival

> **Faz Durumu:** Faz 0 (Mimari ve Altyapı Tasarımı).  
> **Motor:** Godot 4.3-stable (`Mobile` / Vulkan Forward Mobile renderer).  
> **Hedef Donanım:** Orta-üst sınıf Android (~8 GB RAM, Exynos 2400 sınıfı) — `arm64-v8a` APK + masaüstü test derlemesi.  
> **Bütçe:** 0 TL (yalnızca `assets_manifest.json` içindeki doğrulanmış CC0 / CC BY 4.0 / Mixamo ücretsiz varlıklar).

---

## 1. Genel Oyun Vizyonu ve Çekirdek Döngü

**Deadzone**, *The Forest* tarzındaki hayatta kalma, kaynak toplama, crafting ve hayalet şablon (blueprint) inşa derinliğini; tek bir ada yerine **şehirler, köyler, yoğun ormanlar, otoban ağı ve özel yüksek-risk/yüksek-ödül (POI) mekânları** barındıran geniş bir açık dünya zombi hayatta kalma oyunuyla birleştirir.

**Çekirdek Oynanış Döngüsü:**
1. **Keşfet & Yağmala (Loot):** Uçak enkazından başla; orman ve köylerde temel kaynak topla, otobanları takip ederek şehir ve özel POI mekânlarına ilerle.
2. **Hayatta Kal & Üret (Craft):** Can, dayanıklılık, açlık, susuzluk ve enfeksiyon dengesini yönet; odun/taş/hurda ile alet, barikat, mühimmat ve ilaç üret.
3. **İnşa Et & Savun (Build):** İstediğin orman açıklığına veya şehir binasının etrafına blueprint hayalet yapılar (duvar, kule, kazık tuzak, kamp ateşi, sandık, yağmur toplayıcı) kur.
4. **Savaş & Sürü Yönetimi (Combat & Horde):** FPS veya TPS kamerayla yakın dövüş (balta, mızrak, sopa) ya da ateşli/menzilli silahlar (yay, tabanca, pompalı, tüfek, M700 keskin nişancı) kullan. **Ateşli silah sesleri yakındaki zombi sürülerini üzerine çeker.**

---

## 2. Dünya Ölçeği ve Biyom Topolojisi

- **Toplam Harita Boyutu:** `4096 m × 4096 m` (`16 km²`).
- **Chunk Izgarası:** `32 × 32` chunk — her chunk `128 m × 128 m`.
- **Koordinat Düzeni:** Merkez `(0, 0)` noktası; `X/Z ∈ [-2048, +2048]`.

### Harita Yerleşim Şeması

```text
+-------------------------------------------------------------------+
|  [Askeri Us & Bunker]        OTOBAN KUZEY HALKASI    [Havaalani]  |
|    (Tier 4, KB)        ==============================  (Tier 4)   |
|         \                      ||                    /            |
|  [Hapishane]                   ||            [Endustri / Hangar]  |
|   (Tier 4)                     ||                 (Tier 3-4)      |
|         \               [BUYUK SEHIR]               /             |
|          +=======  (Hastane, Banka, Polis,   ======+              |
|   [YOGUN ORMAN]    Apartman, Okul, Kutuphane)  [Kuzey Tren Ist.]  |
|    & Kamp/Gol             ||                      (Tier 3)        |
|        (Ucak Enkazi *)    ||                                      |
|         Baslangic         ||  [Otoban Benzin Ist.]                |
|                           ||      (Tier 1)                        |
|   [Koy 1: Ciftlik]   ====+====   [Koy 2: Mezarlik]  [Koy 3: Orman]|
|      (Tier 2)        OTOBAN GUNEY HALKASI (Tier 2)     (Tier 2)   |
+-------------------------------------------------------------------+
```

### 5 Biyom Özeti

| Biyom | Yüzde | Tehdit | Temel Kaynaklar & Loot | Ana Ücretsiz Paketler (`assets_manifest.json`) |
| :--- | :---: | :---: | :--- | :--- |
| **1. Yoğun Orman & Başlangıç Bölgesi** | ~34% | Düşük–Orta | Odun, taş, lif, mantar, meyve, ilk uçak enkazı lootu | `kaykit_forest_nature`, `kenney_nature_kit`, `quaternius_stylized_nature`, `mint_poi_airliner` |
| **2. Şehir & Endüstriyel Merkez** | ~20% | Yüksek–Çok Yüksek | Hurda, ilaç, silah, mühimmat, elektronik, barikatlık bina | `kenney_city_commercial`, `kenney_city_industrial`, `quaternius_ultimate_buildings`, `kaykit_city_builder_bits`, `itch_majadroid_apocalyptic_city`, `itch_soresa_ruined_city` |
| **3. Köyler & Banliyö (3 Köy + Mezarlık)** | ~18% | Orta | Gıda, su, tarım/marangoz aletleri, düşük kalibre silahlar | `quaternius_medieval_village`, `kenney_city_suburban`, `kenney_graveyard_kit` |
| **4. Otoban Ağı & Yol Kenarı** | ~16% | Orta–Yüksek (Açık Sürü Rotası) | Yakıt, araç hurdası, tamir kiti, çanta | `kenney_city_roads`, `quaternius_modular_streets`, `itch_horde_highway_props`, `kenney_car_kit`, `quaternius_cars_pack` |
| **5. Özel POI / Yüksek Güvenlik Bölgesi** | ~12% | Ekstrem (Boss/Elite) | Ağır ateşli silahlar, M700, zırh, telsiz, bunker ekipmanı | `mint_poi_*`, `sketchfab_military_outpost`, `sketchfab_bunker_pack`, `sketchfab_prison_interior`, `sketchfab_industrial_hangars`, `kaykit_dungeon_bunker` |

---

## 3. Özel Loot Mekânları (POI) ve Tier Tablosu

| Tier | Mekân | Paket / Manifest ID | Ana Ödül | Yükleme Stratejisi |
| :---: | :--- | :--- | :--- | :--- |
| **1** | **Uçak Enkazı (Başlangıç)** | `mint_poi_airliner` (~19k üçgen) | İlk balta, çakmak, bandaj, konserve | Sabit başlangıç landmark chunk |
| **1** | **Terkedilmiş Benzin İstasyonları** | `sketchfab_gas_station` | Yakıt, içecek, alet | Otoban chunk sahnesi |
| **2** | **Terkedilmiş Okul & Kütüphane** | `mint_poi_school`, `mint_poi_library` | Sırt çantası, blueprint notları, gıda | Tekil chunk sahnesi + `OccluderInstance3D` |
| **2** | **Köyler & Mezarlık** | `quaternius_medieval_village`, `kenney_graveyard_kit` | Odun, tohum, aletler (mezarlıkta nadir iskelet zombi) | Birleşik köy chunk + `MultiMeshInstance3D` |
| **3** | **Polis Merkezi & İtfaiye** | `mint_poi_police`, `mint_poi_fire_station` | Tabanca, pompalı, balta, ilk yardım | Tekil chunk sahnesi + iç mekân loot spawner |
| **3** | **Hastane, Banka & Tren İstasyonu** | `mint_poi_hospital`, `mint_poi_bank`, `mint_poi_train_station` | Antibiyotik, nadir elektronik/telsiz, endüstriyel malzeme | Tekil chunk sahnesi + `OccluderInstance3D` |
| **4** | **Havaalanı Terminali & Hangarlar** | `mint_poi_airport_terminal`, `sketchfab_industrial_hangars` | Büyük açık alan sürü savaşı, askeri/havacılık lootu | Geniş chunk + agresif mesafe LOD |
| **4** | **Hapishane (Prison Interior)** | `sketchfab_prison_interior` | Yüksek güvenlikli teçhizat, mühimmat | Airlock / alt-sahne (`sub-scene`) streaming |
| **4** | **Askeri Üs & Yeraltı Bunkerları** | `sketchfab_military_outpost`, `sketchfab_bunker_pack`, `kaykit_dungeon_bunker` | M700 keskin nişancı, ağır mühimmat, telsiz (`itch_walkie_talkie`) | Dış üs açık chunk + iç bunker airlock geçişli alt-sahne |

---

## 4. Mobil Performans ve Chunk Streaming Mimarisi

**Hedef Bütçeler (8 GB RAM, Exynos 2400 sınıfı):**
- **Kare Hızı:** 60 FPS hedef (termal düşüşte 45 / 30 FPS dinamik ölçekleme fallback).
- **Bellek (RAM):** `< 2.2 GB` toplam süreç belleği.
- **Draw Call:** Şehir `< 150`, Orman `< 100`.
- **Görünür Üçgen:** `< 450.000` üçgen / kare.
- **Doku Politikası:** Maksimum **`1024 × 1024` (1K)**, **ETC2/ASTC** VRAM sıkıştırma (Godot 4 `import_etc2_astc=true`).

### Chunk Streaming Halkaları (`128 m` / chunk)

```text
  [ > 450 m ]   : Bellekten bosaltilir (delta degisiklikleri diske yazilir)
  [ 320-450 m ] : 7x7 Siluet / HLOD / sis ile yumusak kaybolma
  [ 192-320 m ] : 5x5 Gorsel LOD (carpisma/AI kapali, MultiMesh + dusuk LOD)
  [   0-192 m ] : 3x3 Tam Aktif (fizik, etkilesim, loot, yakin AI)
```

- **Asenkron Yükleme:** `ResourceLoader.load_threaded_request` kullanılarak kare başına **maksimum 1 chunk / 2 ms** bütçe sınırı uygulanır (takılma/stutter önleme).
- **Instancing:** Ağaçlar, kayalar, çalılar, bariyerler, sokak lambaları, enkaz arabalar ve uzak zombi sürüleri mutlaka **`MultiMeshInstance3D`** ile çizilir. (KayKit Forest Nature Pack tek atlas doku sayesinde mobilde çok yüksek performans verir.)
- **Culling & LOD:** Frustum culling (varsayılan açık), Godot 4 otomatik mesh LOD + `visibility_range_begin/end` + `visibility_range_fade_mode`, şehir bloklarında **`OccluderInstance3D`** occlusion culling.
- **Sis & Işık:** Ağır `VolumetricFog` **kapalıdır**. Ucuz derinlik/yükseklik sisi (`Fog` + `ProceduralSkyMaterial` veya 1K Poly Haven HDRI), tek gölge atan `DirectionalLight3D` (`shadow/size=1024`).
- **Chunk Delta Kalıcılığı:** Kesilen ağaçlar, toplanan loot ve oyuncunun inşa ettiği yapılar chunk koordinatı (`cx_cz`) altında hafif JSON/binary delta olarak kaydedilir; oyuncu uzaklaşıp geri döndüğünde değişiklikler korunur.

---

## 5. FPS / TPS Çift Kamera, Hayatta Kalma, Silah ve İnşa Mimarisi

### Çift Kamera Sistemi (`CameraRig`)
- **FPS Modu:** Göz hizası `Camera3D` + ayrı `viewmodel` render katmanı (`3d_render/layer_2`) — silah ve aletlerin duvar içine girmesi engellenir.
- **TPS Modu:** `SpringArm3D` omuz üstü kamera, nişan almada yumuşak zoom, duvar çarpışma koruması.
- **Geçiş:** Klavye `V` veya mobil HUD üzerindeki tek dokunuşlu **`FPS / TPS`** butonu (`GameConfig.camera_mode_changed` sinyali).

### Hayatta Kalma Parametreleri
- **Can (HP)**, **Dayanıklılık (Stamina)**, **Açlık**, **Susuzluk**, **Kanama / Enfeksiyon**, **Ses & Gizlilik Göstergesi**.
- **Gece-Gündüz & Hava Döngüsü:** Gece görüş mesafesi daralır, fener/kamp ateşi önem kazanır ve zombi saldırganlığı artar.

### *The Forest* Tarzı Blueprint Hayalet İnşa Sistemi
- **Ağaç Kesme:** `MultiMeshInstance3D` içindeki bir ağaca balta ile vurulduğunda ilgili örnek gizlenir/delta kaydedilir ve yerine fiziksel devrilen ağaç + kütükler (`RigidBody3D` / pickup) doğar.
- **Hayalet Şablonlar (Blueprints):** Temel, Duvar, Kapı/Barikat, Gözetleme Kulesi, Kazık Tuzak, Kamp Ateşi, Yağmur Toplayıcı, Depolama Sandığı, Mevcut Binalara Pencere/Kapı Barikatı.
- **Kademeli Malzeme Ekleme:** Yerleştirilen yarı saydam şablona odun/taş/hurda eklendikçe yapı kademeli olarak tamamlanır.

### Yakın Dövüş, Ateşli Silahlar & Akustik Sistem
- **Yakın Dövüş:** Balta, sopa, mızrak, bıçak (dayanıklılık tüketir, sessizdir).
- **Menzilli / Ateşli Silahlar:** Yay (sessiz), tabanca, pompalı tüfek, piyade tüfeği (`quaternius_ultimate_guns`), M700 keskin nişancı (`itch_m700_sniper`), molotof/işaret fişeği.
- **Akustik Gürültü Yayılımı:** Her silah ve aksiyon belirli bir metre yarıçapında gürültü olayı (`NoiseBus`) yayar (ör. yay `8 m`, tabanca `65 m`, pompalı `110 m`, tüfek `130 m`). Yakındaki zombi sürüleri bu konuma yönelir.

---

## 6. Zombi Sınıfları ve 3 Katmanlı Sürü (Horde) Mimarisi

```text
Katman 1 (0 - 45 m)   : Maks 25-35 tam CharacterBody3D + Skeleton3D + NavigationAgent3D
Katman 2 (45 - 130 m) : 80-150 uzak suru zombisi MultiMeshInstance3D (Mint 1.078 ucgen model)
Katman 3 (> 130 m)    : 1 Hz veri tabanli makro suru gocu (otoban ve sehir rotalari)
```

- **Katman Geçişi (Promotion/Demotion):** Oyuncuya yaklaşan veya ses duyan Katman 2 `MultiMesh` örnekleri, `45 m` içinde havuzdaki tam Katman 1 `CharacterBody3D` zombisine terfi eder; uzaklaşanlar tekrar `MultiMesh` katmanına düşürülür.

| Sınıf | Davranış | Model Kaynağı | Üçgen / Rig Notu |
| :--- | :--- | :--- | :--- |
| **Walker (Sürü Ana Modeli)** | Yavaş, kalabalık gruplar | `mint_lowpoly_zombie_horde` (+ varyantlar) | **1.078 üçgen** (ana `MultiMesh` modeli) |
| **Runner** | Hızlı, gürültüye anında koşan | `quaternius_zombie_apocalypse_kit` / `vinish_zombies_elite` | Elit sürümde `≤ 12k` decimated |
| **Crawler** | Alçak silüet, bacaklara/çalı içinden saldırı | `vinish_zombies_elite` | **Decimate zorunlu**, CC BY 4.0 |
| **Brute / Tank (Boss-Elite)** | Yüksek can, barikat yıkıcı, aynı anda en fazla 2–3 | `vinish_zombies_elite` | 59k–91k ham → **≤ 12k üçgen**, CC BY 4.0 |
| **Enfekte Köpek** | Hızlı devriye/takipçi | `quaternius_zombie_apocalypse_kit` | Low-poly CC0 |
| **İskelet Varyantı** | Mezarlık / Bunker özel düşmanı | `itch_winged_skeleton_zombie` | Lisans import öncesi doğrulanır |

> **Rig İzolasyon Kuralı:** `mixamo_65_bone` (Mixamo / Vinish.Dev), `quaternius_humanoid` ve `mint_lowpoly` iskeletleri birbirine **karıştırılmaz**. Her rig ailesi kendi `AnimationLibrary` kaynağıyla çalışır.

---

## 7. Faz Bazlı Yol Haritası

| Faz | Kapsam | Çıkış Kriteri |
| :--- | :--- | :--- |
| **Faz 0 (Mevcut — Onay Bekliyor)** | Klasör ağacı, `.gitignore`, `assets_manifest.json`, `CREDITS.md`, mimari plan, `project.godot`, `export_presets.cfg`, doğrulama scriptleri, GitHub Actions APK CI ve ilk boş/temel derleme. | Yeşil CI APK (`arm64-v8a`, `apksigner verify` geçmiş) + kullanıcı onayı. |
| **Faz 1 — Çekirdek Karakter & Kontrolcü** | Quaternius/placeholder oyuncu, FPS/TPS geçişli `CameraRig`, mobil dokunmatik joystick/butonlar, temel hareket/stamina, ilk orman test sahnesi. | Telefonda akıcı 60 FPS hareket + FPS/TPS geçişi + APK Artifact. |
| **Faz 2 — Açık Dünya & Chunk Streaming** | `32×32` chunk streaming yöneticisi, 1K dokular, `MultiMesh` orman (`KayKit`), otoban/şehir blokları (`Kenney`/`Quaternius`), uçak enkazı (`mint_poi_airliner`), chunk delta sistemi. | 150 draw call altında şehir + akıcı chunk yükleme. |
| **Faz 3 — Sürü AI, Hayatta Kalma & Savaş** | 3 katmanlı zombi sürüsü (Mint 1.078 üçgen), yakın dövüş + ateşli silahlar (`quaternius_ultimate_guns`), akustik gürültü sistemi, açlık/susuzluk/can/crafting/inşa (blueprint). | Sürü etkileşimi, ağaç kesme ve inşa edilen yapının kalıcılığı. |
| **Faz 4 — Özel POI Mekânları & Tier 4 İçerikler** | Hastane, Polis, Okul, İtfaiye, Banka, Tren İstasyonu, Havaalanı, Hapishane, Askeri Üs, Bunker airlock alt-sahneleri, M700, Telsiz, decimated Vinish Boss (CC BY 4.0). | Tüm Tier 1–4 POI loot tabloları ve `CREDITS.md` doğrulaması. |
| **Faz 5 — Cilalama, Ses, Profiling & Release** | Android cihaz üzerinde 30 dk termal/FPS/RAM testi, dinamik kalite ayarı, ses atmosferi, `v1.0.0` tag Release APK. | Stabil mobil sürüm. |

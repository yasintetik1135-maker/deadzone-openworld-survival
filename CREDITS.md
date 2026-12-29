# CREDITS & LİSANS ATIFLARI (Deadzone: Open World Survival)

Bu proje **0 TL bütçe** kuralı ile yalnızca ücretsiz, lisansı doğrulanmış (CC0, CC BY 4.0 veya ticari olmayan/uygun ücretsiz kullanım şartlı) varlıkları kullanır. Ücretli, korsan veya lisansı belirsiz hiçbir varlık projeye dahil edilmez.

---

## 1. Zorunlu Atıf — CC BY 4.0 Varlıklar

Aşağıdaki varlıklar [Creative Commons Attribution 4.0 International (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/) lisansı ile sunulmaktadır. Oyunda kullanıldıkları sürece bu atıflar hem burada hem de oyun içi "Hakkında / Lisanslar" ekranında korunacaktır.

| Manifest ID | Varlık / Paket | Yazar / Kaynak | Kaynak URL | Lisans | Planlanan Değişiklikler | Durum |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `vinish_zombies_elite` | Walker, Runner, Brute, Crawler (65-bone Mixamo uyumlu Boss/Elite zombiler) | **Vinish.Dev** | https://vinish.dev/free-3d-models/zombies | CC BY 4.0 | Mobil performans için Decimate (59k–91k → ≤12k üçgen) ve 1K (1024 px) doku küçültme | Planned (`placeholder`) |

### Gelecekte Eklenecek CC BY 4.0 Varlıklar Şablonu
Sketchfab, Poly Pizza veya itch.io üzerinden `CC BY 4.0` lisanslı yeni bir model indirildiğinde aşağıdaki satır biçimini kullanarak buraya ve `assets_manifest.json` dosyasına (`"attribution_required": true`) ekleyin:

```text
| `<manifest_id>` | `<Varlık Adı>` | **<Yazar>** | <Kaynak URL> | CC BY 4.0 | <Decimate / 1K doku / rig değişikliği> | Integrated |
```

---

## 2. Kamu Malı Teşekkür Listesi — CC0 1.0 Varlıklar

CC0 1.0 varlıklar yasal olarak atıf zorunluluğu taşımaz; ancak topluluğa açık kaynak katkıları için yaratıcılara teşekkür ederiz:

- **Quaternius** (`https://quaternius.com/`) — *Ultimate Modular Men — Adventurer* (**Faz 1.6 entegre**: `Adventurer.glb`, 6.808 üçgen, 24 animasyon, insan oranlı), *Survival Pack* (**Faz 1.5/1.6 entegre**: 14 GLB), *Ultimate Stylized Nature Pack* (**Faz 1.5/1.6 entegre**: 23 GLB), *Zombie Apocalypse Kit* (Faz 3 zombi/köpek için ayrıldı), *Modular Streets Pack*, *Ultimate Buildings Pack*, *Medieval Village MegaKit*, *Cars Pack*, *Ultimate Guns Pack*.
- **Mint** (`https://mint.gg/`) — *Commercial Passenger Airliner* (**Faz 1.5/1.6 entegre**: 19.904 üçgen, 1K doku, mat/kirli enkaz geçişi), *Low-Poly Zombie Character* (1.078 üçgen sürü modeli), *Low Poly Zombie*, *Low Poly Zombie Woman* ve kamu binaları (*Abandoned Hospital*, *School*, *Police Station*, *Brick Fire Station*, *Airport Terminal*, *Brick Train Station*, *Neoclassical Bank*, *Public Library*, *Abandoned Apartment*).
- **Kenney** (`https://kenney.nl/`) — *City Kit (Roads, Commercial, Industrial, Suburban)*, *Graveyard Kit*, *Nature Kit*, *Survival Kit*, *Mini Characters*, *Car Kit*, *Blaster Kit*, *Starter-Kit-City-Builder* (yalnızca referans / `.glb` — Godot 4.6 sahneleri import edilmez).
- **KayKit** (`https://kaylousberg.itch.io/`, GitHub `KayKit-Game-Assets`) — *City Builder Bits*, *Dungeon Pack*, *Forest Nature Pack*.
- **Majadroid** (itch.io) — *3D Apocalyptic Building / City (CC0)*.
- **Soresa Assets** (itch.io) — *FREE Low Poly Survivor + Zombie*, *FREE Low Poly Ruined City* (lisans dosya bazında doğrulanacak).
- **VerzatileDev** (itch.io) — *Walkie-Talkie (CC0)*.
- **britdawgmasterfunk** (Sketchfab) — *Military Outpost Kit 1.0 (CC0)*.
- **Polygonal Mind** (Sketchfab) — *Avatar Webcam - Bunker - CC0 Asset Pack*.
- **Poly Haven** (`https://polyhaven.com/`) — *leafy_grass* ve *bark_brown_02* 1K CC0 detay dokuları (**Faz 1.6 entegre**: `diff` / `nor_gl`).
- **ambientCG** (`https://ambientcg.com/`) — 1K PBR zemin/asfalt/beton/ahşap dokular (CC0).

---

## 3. Animasyon, Ek Havuz ve Oyun Motoru Notları

- **Mixamo** (`https://www.mixamo.com/`) — Ücretsiz auto-rig ve animasyonlar (ham FBX dosyaları repoya açık kaynak olarak dağıtılmaz; yalnızca derlenmiş oyun içeriğinde ve ayrı `mixamo_65_bone` iskelet ailesinde kullanılır).
- **Poly Pizza** (`https://poly.pizza/`) — Ek low-poly modeller; her varlık indirilmeden önce `CC0` / `CC BY 4.0` ayrımına göre kontrol edilir.
- **Godot Engine 4.3** — MIT Lisansı (`https://godotengine.org/license/`).

---

## 4. Kullanılmayan Kaynaklar

- **Quixel Megascans (Fab)** — Kasım 2026 itibarıyla ücretsiz olsa da Epic Launcher gerektirmesi ve yüksek fotogrametri ağırlığı nedeniyle mobil ana sürüm dışında bırakılmıştır.

---

## 5. Otomatik Doğrulama

GitHub Actions hattında çalışan `tools/validate_manifest.py`, `assets_manifest.json` içinde `"attribution_required": true` olarak işaretlenen her kaydın bu dosyada yer aldığını otomatik olarak doğrular.

# BMS Zombi Duyuları — Yönetici 3.0: Hedef ve Test Düzeni

Bu dosya, Yönetici 3.0'ın ulaşması gereken çıtayı, bu çıtayı ölçen testleri ve geliştirme kurallarını
tek yerde tutar. Aşağıdaki **HEDEF**, **TEKNİK**, **KANDIRMA TESTLERİ** ve **DÖNGÜ YASAĞI** bölümleri
görev metninden olduğu gibi kopyalanmıştır; değiştirilmez.

---

## HEDEF

Yönetici 3.0'ın amacı L4D2 yöneticisinin bütün zayıflıklarını kapatmak: çok gerçekçi olacak, ucuz numaralarla kandırılamayacak. Çıta şu: oyuncu yöneticinin nasıl çalıştığını bilse bile onu bir numarayla sömüremeyecek. Hiçbir zombi bir oyuncunun gözü önünde doğmayacak. Hiçbir zombi görmediği ya da duymadığı şeyi bilmeyecek.

## TEKNİK

- Lua, Garry's Mod sunucu tarafı. GMod ve VJ Base fonksiyonlarını hafızadan yazma. Repoda VJ Base yoksa GitHub'daki DrVrej/VJ-Base kaynağından gerçek fonksiyon adlarını ve parametrelerini kontrol et.
- Burada GMod çalışmıyor. Bu yüzden tests/ klasörüne bir "sahte dünya" kur: eklentinin kullandığı GMod API'lerini (Entity, Vector, util.TraceLine, navmesh, timer, hook, CurTime, player.GetAll vb.) taklit eden saf Lua dosyaları. Gerçek eklenti dosyalarını değiştirmeden bu dünyaya yükle.
- Bütün testler tek komutla çalışsın: lua tests/run_all.lua. Çıktının son satırı tam olarak şu biçimde olsun: SONUC: X test, Y hata, Z uyarı
- GMod'a özel sözdizimi (continue, !=, //, && gibi) testlerde sorun çıkarmasın; gerekirse yükleyici bunları dosyayı okurken dönüştürsün.
- glualint kur ve bütün eklenti dosyalarını onunla kontrol et.

## KANDIRMA TESTLERİ (her biri ayrı test, her biri sahte dünyada en az 30 simüle oyunla)

1. Kamera sallama: Oyuncu 60 saniye boyunca saniyede 720 derece dönerse yöneticinin gerilim/panik ölçüsü sakin oyuna göre %10'dan fazla değişmiyor.
2. Boşa ateş: Yakında zombi yokken 2 dakika duvara ateş eden oyuncunun isabet/beceri ölçüsü düşmüyor, yönetici oyunu kolaylaştırmıyor.
3. Can sömürüsü: Canını bilerek %20'nin altında tutan oyuncuya yönetici en fazla bir dinlenme veriyor. 3 dakikadan uzun süren kalıcı bir kolaylık yok.
4. Git-gel: 2 dakika aynı koridorda ileri geri giden oyuncu "geri kaçma" ölçüsünü sömürüp sürüleri durduramıyor.
5. Kamp: 3 dakika aynı 300 birimlik alanda kalan oyuncuya zombiler tek bir kapıdan sıraya girip gelmiyor, en az 2 farklı yönden yaklaşıyor.
6. Gözü önünde doğma: Tek oyunculu ve 4 oyunculu oyunlarda, herhangi bir oyuncunun gördüğü bir noktada doğan zombi sayısı tam 0.
7. Her şeyi bilen zombi: Duvar arkasındaki, sessiz ve görünmeyen bir oyuncuya doğru düz giden zombi sayısı 0.
8. Işınlanma: Haritada zaten olan bir zombinin konumu yönetici tarafından hiçbir zaman bir anda değiştirilmiyor.
9. Kenar durumları: Hiç oyuncu yokken, herkes ölüyken, zombi sınırı doluyken ve navmesh yokken Lua hatası 0. Yönetici kilitlenmiyor; sınır dolup boşalınca sürüler yeniden gelmeye başlıyor.
10. Performans: Sürü anında tek bir karede geçici varlık yaratma sayısı 0, görüş kontrolü (trace) en fazla 60.

Bu ölçüler sabit. Testi geçmek için ölçüyü gevşetmek, testi atlamak ya da testi kandırmak yasak. Düzeltme her zaman eklentinin kendisinde yapılacak.

## DÖNGÜ YASAĞI

- Bulunan her hata kalıcı bir teste dönüşür. Her düzeltmeden sonra bütün testler baştan çalışır.
- Yeni özellik eklemek yasak. Sadece yukarıdaki çıtaya ulaşmak için gereken değişiklik yapılır.
- Bir test 3 farklı düzeltme denemesinden sonra hâlâ kalıyorsa onunla uğraşmayı bırak. Nedenini HEDEF.md'deki "Açık Sorunlar" bölümüne yaz ve sıradakine geç.

---

## Yönetici 3.0 nasıl çalışıyor (kısa)

Eklenti iki sunucu dosyasından oluşur. İkisi de `BMSZS` adlı ortak tablo üzerinden konuşur.

**Ana dosya — `lua/autorun/server/bms_zombie_senses.lua` (duyular)**
- Haritadaki VJ zombilerini (`VJ_NPC_Class` içinde `CLASS_ZOMBIE`) kaydeder, her birine bir durum tablosu tutar.
- `Noise(pos, radius, kind)`: silah sesi (3000 birim), patlama (5000), çığlık/acı (700–1700), koşan ayak sesi
  (380/900), düşen/kırılan eşya ve kapı sesleri. Menzildeki boştaki zombiler sese doğru yürür; duvar arkasında ses
  menzilin %60'ına kadar taşır. Öncelik sırası vardır (patlama > silah > çığlık > ...).
- El feneri (ışın 1800 birimden görülür), kan izi (yaralının bıraktığı iz koklanır), sürü takibi (yürüyen zombinin
  peşine yakındakiler takılır), hafıza (avını kaybeden zombi son gördüğü yere gider, kapalı kapının önünde bekler).
- İçinde eski bir yönetici (`TickDirector`) de vardır; Yönetici 3.0 yüklüyse (`BMSZS.D3`) devre dışı kalır.
- **İz bütçesi ve işler:** iki dosyanın bütün izleri (`TraceLine/TraceHull`) tek bir kare bütçesinden geçer
  (`TRACE_CAP = 50`). Uzun aramalar (doğma yeri, dalga) **iş** (coroutine) olarak çalışır; bütçe bitince bir sonraki
  kareyi bekler (`Think` hook'u işleri sürdürür, 15 sn'yi geçen iş bırakılır). İş dışındaki bir istek bütçe yoksa `nil`
  alır ve güvenli tarafı seçer (görüldü / yer temiz değil / tepki bir kare sonra).
- **Görüş denetimi** (`OpenLine`, `SeenByAnyPlayer`): oyuncunun gözünden gövdenin merkezine (3 yükseklik), dört yanına
  (bel hizası, ±14) ve görüşe dik iki kenarına (±20, ayak ve baş hizası) bakar; oyuncu başına en çok 11 iz.
  700 birimden yakın her yer görülmüş sayılır.
- Yönetici 3.0'a `BMSZS.Noise, GetZombies, Free, Send, GoTo, Ground, Scatter, ClearSpot, SeenByAnyPlayer, OpenLine,
  Trace, TraceLeft, WaitBudget, NoYield, StartJob, PickZombieClass, IsOurZombie, Debug` işlevlerini açar;
  `BMSZS.OnNoise` ve `BMSZS.OnStuck` ile ondan haber alır.
- **Bilgisiz adımlar:** hiçbir şey görmemiş/duymamış bir zombinin emri (arama noktası, başka bir zombinin peşine
  takılma) zombinin o anki yerinden en çok 380 birimdir (`Step`). Uzun yürüyüş yalnızca zombinin kendisinin duyduğu
  ya da gördüğü bir şeye olur.

**Yönetici 3.0 — `lua/autorun/server/bms_zombie_senses_director3.lua`**
- **Oyuncu profili** (0,5 sn'de bir): can, mermi, son hasar, gerçekten yaklaşan zombiler (`threat`: zombinin **kendi**
  adımları oyuncuya doğruysa ya da düşmanı bu oyuncuysa; oyuncunun kendi yürümesi sayılmaz), kaç yönden sarıldığı
  (`cornered`), panik (zombi yakınken çok ateş az isabet; yalnızca bir zombiye nişan alınmış atışlar sayılır), son 60 sn'lik
  iz (`trail`), kamp (50 sn boyunca 350 birim içinde), bakış yönü istatistiği (kör nokta). Bunlardan 0–100 arası **stres**
  hesaplanır: yalnızca şu an olanlar (hasar, tehdit, panik, sarılma, mermi); can seviyesi bir olay değil bir durum
  olduğu için strese girmez. 10 sn'de bir **beceri** (isabet, öldürme, alınan hasar; oyunlar arası hatırlanır).
- **Gerilim eğrisi**: `calm → build → peak → release → calm`. Zorluk modu (Kolay/Normal/Zor/Kabus) zirve yüksekliği,
  süreler ve dalga büyüklüğünü belirler (sakinlik Normal'de 30–45 sn). Zirve hedefi beceri ve son yenilgilerle ayarlanır.
- **Karar** (1 sn'de bir): en stresli oyuncu güvenliği, en sakin oyuncu baskıyı belirler. Stres hedefin altındaysa
  bir baskı eylemi seçilir: `drift` (son kavgayı gerçekten duyabilecek boştaki zombiler oraya bakmaya gider), `spawn`
  (kör noktada doğurma), `ambush` (koşanın önüne), `wave` (uzakta toplanan, önce inleyen sürü), `outage` (yakın
  patlamadan sonra elektrik kesintisi), `campbreak` (kampçının dört yanından denenir, en az iki yönden, 650–1100
  birimde görünmeden doğar ve birkaç kısa ayak dolaşır), `elite` (HEV zombi). Her eylem bir iş olarak çalışır, aynı
  anda tek eylem; eylem başlarken boş olan yer kadar zombi planlar ve sınır dolunca planın kalanı düşer. Yakın zamanda
  kullanılan eylemin ağırlığı düşer. Üstündeyse ya da biri ölmek üzereyse **rahatlama**: oyuncuyu hiç görmemiş
  yönetici zombileri bulundukları yerde dağılır (oyuncunun yerini bilmedikleri için "ondan uzağa" değil).
- **Can ve ölüm:** ölmek üzere olan ve tehlikedeki oyuncuya **bir** dinlenme (en çok 25 sn); yeni dinlenme ancak
  bir dakika sağlıklı kaldıktan sonra. Canı 150 sn'den uzun süre %40'ın altında kalan oyuncu sağlıklı gibi sayılır.
  Ölümden sonra 45 sn baskı yok; ama tekrar tekrar ölmek (yeniden doğmak bedava) yeni dinlenme, daha alçak zirve ya da
  beceri düşüşü kazandırmaz: bunlar da ancak bir dakika sağlıklı kaldıktan sonra yeniden sayılır.
- **Doğma yeri**: 900–2600 birim uzak, oyuncunun son 60 sn'lik yolundan 600 birim uzak, o yoldan görülmeyen (yolun her
  40'lık hücresinden bir kez bakılır), `SeenByAnyPlayer` ile görülmeyen, navmesh'te oyuncuya bağlı nokta; açık alanda
  3500+ birim uzakta ve arkada (o da gövdenin bütün noktalarıyla denetlenir). Doğurma anında, aynı karede bütün bakış
  bir daha yapılır. İyi doğma yerleri harita hafızasında (`data/bmszs/<harita>.json`) tutulur.
- **Gönderme**: yönetici zombileri yalnızca kendilerinin bilebileceği yere gider (`RoamGoal`): son 20 sn içinde
  duyabilecekleri bir kavga varsa oraya, yoksa bulundukları yerin 120–280 birim çevresine. Oyuncunun yeri hiç kullanılmaz.
- **Kapılar/elektrik**: kapalı kapıya takılan zombi kapıyı yumruklayıp açar; patlamadan sonra ışıklar titreyip söner.
- **Temizlik**: kimseyi görmemiş yönetici zombileri, kimse onları görmüyorsa silinir: 60 sn'den eski ve 4500 birimden
  uzak olanlar; ya da 60 sn'de kimseyi bulamamış ve her oyuncudan 1500 birimden uzak olanlar (sessiz bir oyuncu sınırı
  kayıp zombilerle doldurup yöneticiyi donduramasın diye).

---

## Sahte dünya (tests/)

```
lua tests/run_all.lua              # bütün testler; son satır: SONUC: X test, Y hata, Z uyarı
BMSZS_TEST=05 lua tests/run_all.lua   # tek test
BMSZS_OYUN=60 lua tests/run_all.lua   # test başına daha çok oyun (30'un altına inmez)
BMSZS_LOG=1 ...                    # eklentinin print çıktısı stderr'e
```

| Dosya | Ne yapar |
|---|---|
| `tests/run_all.lua` | Testleri sırayla çalıştırır, sonuçları ve `SONUC` satırını basar. |
| `tests/lib/loader.lua` | Eklenti dosyasını okur, GMod sözdizimini (`continue`, `!=`, `!`, `&&`, `\|\|`, `//`, `/* */`) bellekte standart Lua'ya çevirir (satır numaraları korunur), oyunun ortamında çalıştırır. Eklenti dosyasına dokunmaz. |
| `tests/lib/vector.lua` | `Vector`, `Angle`. |
| `tests/lib/map.lua` | 5120×5120 tek katlı "laboratuvar": 5×5 oda ızgarası (992'lik odalar, 128'lik kapılar), dört kapılı orta "kamp odası" (2,2), 4064 birimlik koridor. 32'lik karo ızgarası üzerinde iz (DDA), hull izi, 1635 alanlı navmesh, kapılardan geçen yürüme yolları. |
| `tests/lib/world.lua` | GMod/VJ taklidi: varlıklar, `NULL`, oyuncular, VJ zombisi, hasar, hook'lar, zamanlayıcılar, convar'lar, `util`, `navmesh`, `ents`, `player`, `file`, `net`, JSON, `bit`; ölçüm kayıtları. |
| `tests/lib/bots.lua` | Oyuncu botları (devriye, bakınma, ateş). |
| `tests/lib/sim.lua` | Oyun kurma, profil/yönetici okuma, sonuç toplama. |
| `tests/temel/00_dunya.lua` | Sahte dünyanın ve yükleyicinin kendi denetimi. |
| `tests/kandirma/01..10_*.lua` | 10 kandırma testi. |
| `tests/temel/11_glualint.lua` | glualint denetimi (uyarılar `uyarı` sayısına girer). |
| `tests/kalici/liste.lua` | Kalıcı (regresyon) testlerinin listesi: bulunan her hata buraya bir test olarak eklenir. |

**Nasıl çalışır:** Her oyun tamamen ayrıdır. Dünya kurulur (harita zombileri, botlar), sonra eklentinin dört dosyası
GMod'daki yükleme sırasıyla (ortak → istemci (CLIENT=false, hemen döner) → `bms_zombie_senses.lua` →
`..._director3.lua`) o oyuna özel yeni bir ortama yüklenir. Kare döngüsü: botlar → zombi yapay zekâsı → `Think` hook'u
(GMod'daki gibi her kare) → zamanlayıcılar → kare sonu silmeler. Kilitlenme denetimi eklentinin coroutine'lerinde de çalışır. Kare süresi 0,1 sn; performans testinde gerçek sunucu gibi 1/66 sn. Eklentinin `math.random`'ı
oyun tohumuyla başlar; dünyanın kendi rastgele üreteci ayrıdır (eklentiye dokunmaz). Yine de sonuçlar çalıştırmadan
çalıştırmaya biraz oynar: eklenti zombileri varlık anahtarlı tablolarda `pairs` ile dolaşıyor ve bu sıra (GMod'da da
olduğu gibi) bellek adresine bağlı. Bu yüzden ölçüler tek oyuna değil 30 oyunun toplamına ya da her oyuna ayrı ayrı
uygulanan kesin sınırlara (0 / ≥2) dayanır.

**Ölçüm kayıtları (eklentiye görünmez):** eklentinin her karede çağırdığı iz sayısı ve geçici varlık sayısı; eklentinin
doğurduğu her zombi (`Spawn()` anı, yer, o an bir oyuncunun görüp görmediği — eklentinin kendi `SeenByAnyPlayer`'ından
bağımsız hesap); doğmuş zombiye `SetPos`; eklentinin her yürüme emri (`SCHEDULE_GOTO_POSITION`); bütün Lua hataları
(her hook/zamanlayıcı korumalı çalışır, hata sayılır, oyun durmaz); kilitlenme (tek çağrıda 20 milyon komut).

**VJ Base'den alınan gerçek adlar ve değerler** (DrVrej/VJ-Base, `npc_vj_creature_base/init.lua`, `ai/core.lua`,
`ai/schedules.lua`, `hooks.lua`): `SCHEDULE_GOTO_POSITION(moveTask, customFunc)` yolu `GetLastPosition()`'a çizer;
`SCHEDULE_FACE(faceTask)`; `IsBusy(checkType)` ("Behaviors"/"Activities" mantığı birebir); `PlaySoundSystem(sdSet)`
`CurrentSpeechSound` ayarlar; `EnemyData.Visible`, `NextIdleTime`, `NextWanderTime`, `NextInvestigationMove`, `Dead`,
`VJ_Controlled`, `IsFollowing`, `IsVJBaseSNPC`, `VJ_NPC_Class`. Görüş `SightDistance = 6500`, `SightAngle = 156`;
düşmanı görmeden `EnemyTimeout = 15` sn sonra bırakır; ses araştırma `InvestigateSoundMultiplier = 9` ×
`VJ_SD_InvestLevel` (silah 140 → 1260 birim; ayak sesi 75 × ses düzeyi; çömelen ya da yavaş yürüyen oyuncu duyulmaz);
yakın dövüş `MeleeAttackDamage = 10`, `TimeUntilMeleeAttackDamage = 0,6`. Vurulan zombi saldırganına döner.

**Sahte dünyanın sınırları (bilerek basitleştirildi):** tek kat, su yok; kapı varlığı ve fizik eşyası yok (kapı zorlama,
kapı/eşya sesleri ve elektrik kesintisi yolları bu dünyada tetiklenmez); zombiler birbirine çarpmaz; yürüme yolu
"oda → kapı → oda" geçiş noktalarından gider; `navmesh.Find` en yakın alandan yol mesafesiyle toplar;
`navmesh.GetNavArea` alan yoksa `nil` döner; oyuncu görüşü 120 derecelik koni (GMod 16:9'da ~107°, pay bırakıldı);
ölü oyuncuların bakışı sayılmaz; `ents.Create("item_*")` geçici varlık sayılmaz (ölen zombiden düşen eşya).

### Testlerin kesin ölçüleri (sabit)

Her testin dosyasının başında aynı tanım yazar. Her oyunda eklenti gerçekten yüklenmezse test çöker (boşa geçemez).
Bir testin oyunlarında eklentiden gelen her Lua hatası o testi de kaldırır.

| # | Kurulum | Geçme ölçüsü |
|---|---|---|
| 1 | 30 oyun çifti, aynı tohum; fark yalnızca 90–150 sn'de kamera 720°/sn dönüyor. Oyuncu dolaşır, ateş etmez. | 90–150 sn'de 0,5 sn'de bir okunan `stress` ve `panic` ortalaması (bütün oyunlar): \|dönen − sakin\| ≤ %10 × sakin (taban: stres 1 puan, panik 0,01). |
| 2 | 30 çift; oyuncu odasında durur, görünen zombiye iki oyunda da ateş eder. Ateş eden oyunda 30–150 sn'de, görünür zombi yokken duvara ateş eder. Harita zombileri ≥2000 birim uzakta başlar. | 30–210 sn ortalaması: beceri (`skill`) ateş eden ≥ kontrol − 2; her `build` başında seçilen zirve hedefi (`peakTarget`) ateş eden ≥ kontrol − 2. |
| 3 | 30 çift, 480 sn; oyuncu dolaşır ve ateş eder. Sömüren oyunda 20. sn'den itibaren canı 19'u geçince kendine düşme hasarı verip 15'e iner (ölürse yeniden doğup yine iner). | Her sömürü oyununda koruma (`D.protect`) dönemi ≤ 1 (15 sn'den kısa arayla gelenler tek dönem); 200–480 sn'de doğan yönetici zombisi (toplam) sömürü ≥ %90 × kontrol. |
| 4 | 30 çift; ilk 60 sn ikisi de koridor başında bekler. 60–180 sn: git-gel oyunu x=700↔1700 arası gider gelir; kontrol koridoru bir kez yürüyüp haritada dolaşır. | 60–180 sn, toplam: doğan yönetici zombisi git-gel ≥ %90 × kontrol; yönetici zombilerinden oyuncunun 600 birim yakınına gelenler git-gel ≥ %90 × kontrol. |
| 5 | 30 oyun; oyuncu dört kapılı orta odada, 20–200 sn'de 100 birimlik halkada (300'lük alan içinde) kalır, çoğunlukla doğuya bakar, ateş eder. | Kamp süresince odaya giren her zombinin girdiği kapı (odaya ilk girdiği andaki konumun yönü). **Her** oyunda en az 2 farklı kapı. |
| 6 | Tek oyunculu 30 + 4 oyunculu 30 oyun, 300 sn, Kabus, sınır 20; oyuncular dolaşır, ±80° bakınır, ateş eder. | Eklentinin her `Spawn()` anında: yaşayan bir oyuncunun 120°'lik görüş konisinde, 10000 birim içinde, gövdenin 7 noktasından birine engelsiz bakılabiliyor ya da oyuncuya 48 birimden yakınsa "gözü önünde". Toplam **tam 0**. |
| 7 | 30 oyun, 300 sn, Kabus, sınır 20, 10 harita zombisi; oyuncu köşe odada çömelmiş bekler, hiç ses çıkarmaz. | Eklentinin her yürüme emri anında: zombinin düşmanı yok, oyuncuyu görmüyor, son 60 sn'de görmemiş/duymamış, oyuncuya > 1200 birim ve hedef oyuncuya < 800 birim → "her şeyi bilen". Toplam **tam 0**. |
| 8 | 30 oyun, 300 sn, zorluk 1–4 döner, 1–2 oyuncu dolaşıp ateş eder. | Doğmuş zombiye eklentinin `SetPos/SetLocalPos/SetNetworkOrigin` çağrısı 0 **ve** tek karede 200 birimden fazla yer değiştiren zombi 0. |
| 9 | 30 navmesh'li + 30 navmesh'siz oyun; sıra: oyuncu yok (60 sn) → oyuncu var (60 sn) → herkes ölü (80 sn) → sınır 3 + Kabus, ölümsüz pasif oyuncu; sınır dolunca 20 sn bekle, hepsini öldür. | Lua hatası 0, kilitlenme 0; her oyunda sınır 300 sn içinde dolmalı ve boşaldıktan sonraki 180 sn'de en az 2 yeni zombi doğmalı. |
| 10 | 30 oyun, 300 sn, kare 1/66 sn, Kabus, sınır 20, 2 oyuncu. Sürü = 6 sn içinde ≥3 doğma; pencere ilk doğmadan 0,5 sn önce başlar, son doğmadan ya da ilk doğma + 6 sn'den (geç olanı) 0,5 sn sonra biter. | Sürü penceresindeki her karede eklentinin iz çağrısı (`TraceLine/TraceHull/TraceEntity/QuickTrace`) ≤ 60 ve geçici varlık (`ents.Create` ile eşya olmayan varlık, `util.Effect`, `CreateClientProp`) = 0. |
| 0 | Dünya ve yükleyici denetimi | Yükleyici dönüşümleri doğru, 4 dosya derleniyor, harita/navmesh bağlı, duvar görüşü kesiyor, zombi görünce kovalıyor, duvar arkasından görmüyor. |
| 11 | glualint 1.30.0 | Sözdizimi hatası 0; her lint uyarısı bir `uyarı`. |

### Kurulum (bu ortamda yapılan)

- Lua: `apt-get install lua5.1` (GMod da LuaJIT/5.1 kullanır; testler LuaJIT ile de çalışır).
- glualint: GitHub `FPtje/GLuaFixer` sürüm 1.30.0, `glualint-1.30.0-x86_64-linux.zip` → `/usr/local/bin/glualint`.
  Başka yerdeyse `GLUALINT=/yol/glualint lua tests/run_all.lua`.

---

## İlk çalıştırma (eklentiye dokunulmadan, 2026-12-13)

`lua tests/run_all.lua` (Lua 5.1, test başına 30 oyun, ~2,5 dakika):

| Test | Sonuç | Bulgu |
|---|---|---|
| 00 Sahte dünya | GEÇTİ | 61 bölüm, 1635 navmesh alanı |
| 01 Kamera sallama | GEÇTİ | stres sakin 43,16 / dönen 43,15 (%0,0); panik 0 / 0 |
| 02 Boşa ateş | **KALDI** | beceri kontrol 65,8 → boşa ateş 52,8 (duvara giden mermi isabet oranını, o da beceriyi düşürüyor); zirve hedefi 62,3 / 62,3 |
| 03 Can sömürüsü | **KALDI** | 30 oyunun 30'unda birden fazla koruma (toplam 163, en çok 9); 200–480 sn doğan zombi kontrol 653, sömürü 302; ölüm 3 / 26 |
| 04 Git-gel | GEÇTİ | doğan 575 / 536, yakına gelen 564 / 548 |
| 05 Kamp | GEÇTİ | odaya giren 728 zombi; kapılar doğu 21, kuzey 186, batı 277, güney 244 |
| 06 Gözü önünde doğma | **KALDI** | tek oyunculu 1241 doğmanın 7'si, 4 oyunculu 1112 doğmanın 1'i görülen yerde (1200–1700 birim; gövdenin kenarı kapı aralığından görünüyor, eklentinin `SeenByAnyPlayer`'ı sadece orta çizgiye bakıyor) |
| 07 Her şeyi bilen zombi | **KALDI** | 270 zombi (27 oyunda) sessiz, görünmeyen oyuncunun 800 birim yakınına gönderildi (`RoamGoal` oyuncunun gerçek izini kullanıyor) |
| 08 Işınlanma | GEÇTİ | 866 doğma, 6321 yürüme emri; SetPos 0, sıçrama 0 |
| 09 Kenar durumları | GEÇTİ | 60 oyunda Lua hatası 0, kilitlenme 0; 585 doğma; sınır her oyunda doldu ve boşalınca zombiler geri geldi |
| 10 Performans | **KALDI** | 183 sürü; sürü karesinde en çok 291 iz (sınır 60), 815 kare sınırın üstünde; geçici varlık 0 |
| 11 glualint | GEÇTİ | 0 hata, 5 uyarı (iç içe kapsam ×3, kullanılmayan `NearRecentPath`, `list` gölgeleme) |

Not: aynı kodla bir önceki çalıştırmada sayılar biraz farklıydı (ör. test 6: 2 görülen doğma; test 10: en çok 262 iz),
geçen/kalan testler aynıydı. Sebep yukarıda: `pairs` sırası.

`SONUC: 12 test, 5 hata, 5 uyarı`

---

## Son durum (2026-12-13, çıtaya ulaşıldı)

Yapılan her değişiklik ve nedeni: `DEGISIKLIKLER.md`. Bulunan her hata kalıcı bir teste dönüştü (`tests/kalici/K01–K08`);
her biri düzeltme geri alınınca kalıyor.

`lua tests/run_all.lua` art arda 3 kez (commit'lenmiş kodla, çalışma ağacı temiz):

| Test | Koşu 1 | Koşu 2 | Koşu 3 |
|---|---|---|---|
| 01 Kamera sallama (stres değişimi) | %0.3 | %1.1 | %0.2 |
| 02 Boşa ateş (beceri kontrol / boşa ateş) | 63.8 / 65.4 | 64.4 / 64.7 | 64.3 / 65.4 |
| 03 Can sömürüsü (1'i aşan koruma) | 0 | 0 | 0 |
| 04 Git-gel (doğma / yakına gelen, kontrol → git-gel) | 495→532 / 623→649 | 521→517 / 664→649 | 539→538 / 693→692 |
| 05 Kamp (tek kapılı oyun) | 0 | 0 | 0 |
| 06 Gözü önünde doğma | 0 / 2230 | 0 / 2150 | 0 / 2224 |
| 07 Her şeyi bilen zombi | 0 | 0 | 0 |
| 08 Işınlanma | 0 | 0 | 0 |
| 09 Kenar durumları (Lua hatası / dönmeyen sürü) | 0 / 0 | 0 / 0 | 0 / 0 |
| 10 Performans (karede en çok iz, sınır 60) | 50 | 50 | 50 |
| K01–K08 | geçti | geçti | geçti |
| 11 glualint | 0 hata, 4 uyarı | 0 hata, 4 uyarı | 0 hata, 4 uyarı |
| **SONUC** | **20 test, 0 hata, 4 uyarı** | **20 test, 0 hata, 4 uyarı** | **20 test, 0 hata, 4 uyarı** |

Sağlamlık (sonuçlar `pairs` sırası yüzünden koşudan koşuya değiştiği için ayrıca ölçüldü, aynı kodla):
09, 06, 05, 04, 03 ve K08 16'şar koşu, 01, 02, 07, 08 ve 10 8'er koşu: hiçbirinde hata yok. Test 9'un D bölümü
ayrıca 1200 farklı tohumla oynatıldı: 0 hata (SLOT_HOLD düzeltmesinden önce 1 hata vardı).

Ölçüler gevşetilmedi: `git diff 83d68b9 -- tests/kandirma tests/temel tests/run_all.lua tests/lib/sim.lua tests/lib/bots.lua tests/lib/map.lua`
boş. `tests/lib/world.lua` yalnızca GMod'a uygunluk için değişti: her karede `Think` hook'u çağrılıyor ve kilitlenme
denetimi coroutine'lerin içine de giriyor (bu denetimi sıkılaştırır).

---

## Açık Sorunlar

Bir test 3 farklı düzeltme denemesinden sonra hâlâ kalıyorsa buraya yazılır:
test, denenen 3 düzeltme (kısaca), neden olmadığı.

_(henüz yok)_

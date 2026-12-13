# DEĞİŞİKLİKLER

Hedef: HEDEF.md'deki çıta. Her düzeltme eklentinin kendisinde yapıldı. Testlerin ölçüleri değişmedi
(`tests/kandirma/`, `tests/temel/`, `tests/run_all.lua`, `tests/lib/sim.lua`, `tests/lib/bots.lua`, `tests/lib/map.lua`
dosyalarına dokunulmadı; `git diff 83d68b9 -- tests/kandirma tests/temel tests/run_all.lua tests/lib/sim.lua tests/lib/bots.lua tests/lib/map.lua` boş).
Bulunan her hata `tests/kalici/` altında kalıcı bir teste dönüştü (K01–K07). Her biri, ilgili düzeltme geri alınınca
kaldığı denenerek doğrulandı.

Başlangıç (eklentiye dokunulmadan): `SONUC: 12 test, 5 hata, 5 uyarı` — 02, 03, 06, 07, 10 kalıyordu.

---

## Eklenti: `lua/autorun/server/bms_zombie_senses.lua` (duyular)

| # | Değişiklik | Neden (hangi test) |
|---|---|---|
| E1 | **Ortak iz bütçesi** `TRACE_CAP = 50`: iki dosyanın bütün izleri `Trace()` üzerinden geçer, kare başına en çok 50. `TraceLeft`, `WaitBudget`, `NoYield` eklendi. | Sürü karesinde 291 iz (sınır 60). Test 10, kalıcı K03. |
| E2 | **İşler (coroutine)**: `StartJob`; bütçe biten iş bir sonraki kareyi bekler, `Think` hook'u (`BMSZS_Jobs`) işleri sürdürür, 15 sn'yi geçen iş bırakılır, iş hatası `ErrorNoHalt` ile yazılır. | Uzun doğma yeri aramaları tek kareye yığılmasın (test 10). |
| E3 | `Ground`, el feneri, `ClearSpot`, eski `FindSpawnSpot` izleri bütçeden geçer; bütçe yoksa güvenli taraf (yer değişmez / zombi atlanır / yer temiz sayılmaz). | Test 10. |
| E4 | `Noise`: duvar boğması izi, zombinin tepki anına (0,1–0,9 sn sonra) taşındı; bütçe yoksa bir kare sonra yeniden denenir. | Bir silah sesi bütün zombiler için aynı karede iz atıyordu (test 10). |
| E5 | **`OpenLine` / `SeenByAnyPlayer`**: gövdenin merkezi (8/40/72), dört yanı (bel hizası ±14) ve görüşe dik kenarları (±20, 12/68); oyuncu başına en çok 11 iz (`SEE_PER_PLAYER`); bütçe yoksa "görüldü". | Kapı aralığından görülen yan/omuz "görünmüyor" sayılıyordu; zombi gözü önünde doğuyordu. Test 6, kalıcı K01. |
| E6 | **Bilgisiz adım `Step` (en çok 380 birim)**: arama kipindeki her nokta ve başka bir zombinin peşine takılan (`NearbyFollow`) zombinin emri, zombinin o anki yerinden en çok 380 birim. | Ulaşamadığı arama merkezinin çevresine ya da hiç duymadığı sesin yanına tek emirde 400+ birim gönderiliyor, gizlenen oyuncunun yanına "bilgili" adımlar çıkıyordu. Test 7, kalıcı K04. |
| E7 | Dışa açılanlar: `BMSZS.Trace, TraceLeft, WaitBudget, NoYield, StartJob, TRACE_CAP, OpenLine, SEE_PER_PLAYER`. | Yönetici 3.0 aynı bütçeyi ve görüş denetimini kullansın. |

## Eklenti: `lua/autorun/server/bms_zombie_senses_director3.lua` (Yönetici 3.0)

| # | Değişiklik | Neden (hangi test) |
|---|---|---|
| D1 | **`AimedAtZombie`**: atış ve panik atışı yalnızca bir zombiye nişan alınmışsa (0,97 koni, 3000 birim) sayılır. | Duvara ateş isabet oranını, beceriyi düşürüp yöneticiyi kolaylaştırıyordu. Test 2, kalıcı K02. |
| D2 | **Tek dinlenme `NeedsProtect`**: ölmek üzere ve tehlikedeki oyuncuya bir dinlenme (25 sn); yenisi bir dakika sağlıklı kaldıktan sonra. Canı 150 sn'den uzun düşük kalan (`chronic`) sağlıklı sayılır. | Canını düşük tutan oyuncu 9 kez koruma alıyor, doğmalar yarıya iniyordu. Test 3. |
| D3 | **Ölüm dinlenmesi satın alınamaz**: tekrar tekrar ölmek (arada sağlıklı bir dakika yoksa) yeni dinlenme, yenilgi sayısı (daha alçak zirve) ya da beceri düşüşü getirmez. Ölümden sonraki baskısızlık 90 → 45 sn. | Yeniden doğmak bedava: kendini öldüren oyuncu her ölümde 90 sn huzur kazanıyordu. Test 3 ve 4, kalıcı K06. |
| D4 | **Stresten can terimi çıkarıldı**: stres yalnızca şu an olanlardan (hasar, tehdit, panik, sarılma, mermi). | Can yenilenmediği için düşük can "kalıcı stres" yapıyor, zirveyi kavgasız erkene çekip dinlenme kazandırıyordu. Test 4. |
| D5 | **Tehdit = zombinin kendi adımları**: "üzerime geliyor mu" zombinin iki bakış arasındaki kendi yer değiştirmesiyle ölçülür (oyuncunun yürümesi sayılmaz). | Duran zombiye yürümek ya da ileri geri yürümek tehdit sayılıyordu. Test 4, kalıcı K05. |
| D6 | **`SeenFromPath` her 40'lık hücreden bir kez bakar**. | İleri geri yürüyen oyuncunun izi yüzlerce tekrar noktayla bakış bütçesini tüketiyor, her yer "görüldü" sayılıyor, dalgalar tek zombiyle kalıyordu. Test 4, kalıcı K07. |
| D7 | **Sakinlik süreleri kısaldı** (Kolay 45–70, Normal 30–45, Zor 20–35, Kabus 15–25 sn; L4D2'nin dinlenmesi 30–45 sn). | Ucuz bir zirve kışkırtıp (peşindeki zombilerin içine geri yürüyüp) uzun dinlenme satın almak bir numaraydı. Test 4. |
| D8 | **`RoamGoal`**: yalnızca zombinin bilebileceği yer: son 20 sn içinde menzilinde olan bir kavga, yoksa kendi çevresinde 120–280 birim (oyuncunun izi/yeri kullanılmaz). | Görmediği oyuncunun gerçek izine gönderiliyordu. Test 7. |
| D9 | **`Order`**: hedefi oyuncudan uzağa iten kısım kaldırıldı (oyuncunun yerini kullanıyordu). | Test 7 (bilgi kuralı). |
| D10 | **Rahatlama (`disperse`)**: ilgisini kaybeden zombi bulunduğu yerde dağılır (`RoamGoal`); "oyuncudan uzağa" yürümez. | Hiç görmediği oyuncunun yönünü biliyordu (HEDEF: görmediğini bilmeyecek). |
| D11 | **Eylemler iş olarak** (`RunAction`): aynı anda tek eylem; `spawn`, `ambush`, `wave` zamanlayıcı yerine iş içinde sırayla; `drift` yalnızca sesi duyabilecek zombileri gönderir (`Hearers`). | Test 10 (iz), test 7 (bilgi). |
| D12 | **`SpawnAt` aynı karede yeniden bakar**: doğurmadan hemen önce, bütün bakışın sığacağı kadar bütçe beklenir ve görüş aynı karede (`NoYield`) yeniden denetlenir; bekleme sırasında sınır dolduysa vazgeçilir. | Yer seçildikten sonra oyuncu dönebiliyordu. Test 6. |
| D13 | **`OutOfEveryView` (uzak noktalar) gövdenin bütün noktalarına bakar** (`OpenLine`). | Uzak doğma yerlerinde yalnızca merkez denetleniyordu. Test 6, kalıcı K01. |
| D14 | **Kamp kırıcı**: 650–1100 birimde (görünmeden, yoldan 600+ uzakta) doğar, dört yan sırayla denenir (biri tıkalıysa grup tek kapıda kalmaz), zombiler 8 kısa ayak dolaşır (her ayak `RoamGoal`), bekleme 150 → 75 sn. Kapıyı oyuncunun yanından zorlama kaldırıldı. | Sessiz kampçı hiç bulunamıyordu (zombiler 900+ birimde bir kez sallanıp duruyordu); zorlama oyuncunun yerini kullanıyordu. Test 5. |
| D15 | **Temizlik**: 60 sn'de kimseyi bulamamış, görünmeyen ve her oyuncudan 1500 birimden uzak yönetici zombisi silinir (önce: 2 dk hareketsiz + 2500). | Sessiz oyuncu sınırı kayıp zombilerle doldurup yöneticiyi donduruyordu. Test 5. |
| D16 | **Plan sınırla biter**: her eylem başlarken boş yer kadar zombi planlar (`FreeSlots`); sınır dolunca planın kalanı düşer (`Full`). | Sınır doluyken bekleyen bir plan, zombiler ölür ölmez aynı anda 3 zombi doğuruyordu. Test 9. |
| D17 | Test kancası `BMSZS.D3SeenFromPath(pos, budget)` (oyun davranışını değiştirmez). | Kalıcı K07. |
| D18 | **Ölen zombinin yeri 3 sn dolu sayılır** (`SLOT_HOLD`, `DirectorCount`). Test kancası `BMSZS.D3Count`. | Son zombi öldükten 0,2 sn sonra yeni bir dalga yerleri aynı anda dolduruyordu; ölümsüz oyuncuyu bulamayan bu zombiler sınırı 180 sn kilitledi (test 9, yaklaşık binde bir oyun). Kalıcı K08. |

## Sahte dünya: `tests/lib/world.lua` (ölçü değil, GMod'a uygunluk)

| # | Değişiklik | Neden |
|---|---|---|
| W1 | Her karede `Think` hook'u çağrılır (GMod'daki gibi). | Eklentinin işleri `Think` ile sürüyor; dünya bu hook'u hiç çağırmıyordu. |
| W2 | Kilitlenme sayacı (20 milyon komut) eklentinin coroutine'lerinde de çalışır. | Lua 5.1'de `debug.sethook` coroutine'lere geçmez; iş içindeki sonsuz döngü yakalanmazdı. Denetim sıkılaştı, gevşemedi. |

Testlerin kendisi, botlar, harita ve ölçüm kodu değişmedi.

## Kalıcı testler: `tests/kalici/`

| Test | Bulunan hata |
|---|---|
| K01 Kenar görünürlüğü | Yalnızca kenardan görünen noktalar eklentiye görünmez geliyordu (E5, D13). |
| K02 Duvara ateş beceri | Duvara giden mermi isabet oranına giriyordu (D1). |
| K03 İz bütçesi | Kare başına iz sınırı yoktu (E1, E2). |
| K04 Bilgisiz adım | Arama/peşine takılma tek emirde 400+ birim (E6). |
| K05 Yürüyen oyuncu tehdit | Oyuncunun kendi yürümesi tehdit sayılıyordu (D5). |
| K06 Ölüm dinlenmesi | Tekrar tekrar ölmek yeni dinlenme kazandırıyordu (D3). |
| K07 Gidip gelen iz | İleri geri iz bakış bütçesini tüketiyordu (D6). |
| K08 Ölen zombinin yeri | Ölen zombinin yeri aynı anda yeniden dolduruluyordu (D18). |

## glualint

Hata 0. Uyarılar 5 → 4. Kalanlar: iç içe kapsam (2), kullanılmayan `NearRecentPath` ve `list` gölgeleme. Bunlar davranış değil
biçim uyarısı; DÖNGÜ YASAĞI gereği yalnızca çıta için gereken değişiklik yapıldı.

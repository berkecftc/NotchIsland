<div align="center">

<img src="docs/logo.png" width="160" alt="NotchIsland logosu">

# NotchIsland

**MacBook çentiğin için Dynamic Island.**<br>
Müzik çalarken, AirPods bağlanınca ve dosya sürüklerken ortaya çıkar, işi bitince çentiğin içinde kaybolur.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-SwiftUI%20%2B%20AppKit-F05138?logo=swift&logoColor=white)
![Bağımlılık yok](https://img.shields.io/badge/ba%C4%9F%C4%B1ml%C4%B1l%C4%B1k-yok-2EA44F)
[![Lisans: MIT](https://img.shields.io/badge/lisans-MIT-3B82F6)](LICENSE)

<img src="docs/music.gif" width="820" alt="Müzik başlayınca ada çentikten açılıyor, imleç üzerine gelince büyüyüp oynatma düğmelerini gösteriyor">

</div>

## Neden NotchIsland?

Çentik uygulamalarının çoğu her şeyi bir arada göstermeye çalışır. NotchIsland yalnızca üç iş yapar ve onları iPhone'daki kadar akıcı yapar. Gösterecek bir şey olmadığında ekranda hiçbir iz bırakmaz.

## Özellikler

### 🎵 Müzik

- **Spotify** ve **Apple Music** çalmaya başladığı anda albüm kapağı ve hareketli ses çubukları
- Üzerine gelince şarkı bilgisi, ileri sarılabilen ilerleme çubuğu ve oynatma düğmeleri
- Ada üzerindeyken iki parmakla sola/sağa kaydırarak sonraki/önceki şarkıya geçme
- Rengini albüm kapağından alan vurgular

### 🎧 AirPods

Kulaklığın bağlandığında modelini, kulaklık ve kutu şarjını gösterir. Bluetooth izni istemez.

<div align="center">
<img src="docs/airpods.gif" width="720" alt="AirPods Pro bağlanınca ada açılıp kulaklık ve kutu şarjını gösteriyor">
</div>

### 📂 Dosya rafı ve AirDrop

- Dosyayı çentiğe yaklaştır, ada açılsın; bırak, rafta beklesin
- Tarayıcıdaki resimleri ve Fotoğraflar'daki fotoğrafları doğrudan sürükle
- Raftan istediğin yere tek tek ya da hepsini birden sürükle
- AirDrop kutusuna bırakarak doğrudan gönder
- Raf dosyaların yalnızca yerini tutar; asılları taşınmaz, silinmez. Diskte aslı olmayan resimlerin kopyası saklanır ve raftan kalktıktan en az bir gün sonra temizlenir

<div align="center">
<img src="docs/shelf.gif" width="720" alt="Dosyalar çentiğe sürüklenip rafa bırakılıyor, ardından AirDrop kutusu vurgulanıyor">
</div>

### 🎨 Özelleştirme

Boyut, renk, kenar çizgisi, ışıma, animasyon karakteri ve hızı. Her değişiklik anında adaya yansır.

<div align="center">
<img src="docs/customize.gif" width="720" alt="Ayarlar değiştikçe adanın ışıması, kenar çizgisi, genişliği ve içeriği değişiyor">
</div>

## Ayarlar

Adaya **sağ tıklayıp "Ayarlar…"** seçeneğini kullan ya da uygulamayı yeniden aç. Pencerenin üstündeki canlı önizleme, gerçek adanın aynısıdır.

<table>
  <tr>
    <td><img src="docs/settings-music.png" alt="Müzik ayarları"></td>
    <td><img src="docs/settings-airpods.png" alt="AirPods ayarları"></td>
  </tr>
  <tr>
    <td align="center"><b>Müzik</b></td>
    <td align="center"><b>AirPods</b></td>
  </tr>
  <tr>
    <td><img src="docs/settings-shelf.png" alt="Dosya rafı ayarları"></td>
    <td><img src="docs/settings-appearance.png" alt="Görünüm ayarları"></td>
  </tr>
  <tr>
    <td align="center"><b>Dosya Rafı</b></td>
    <td align="center"><b>Görünüm</b></td>
  </tr>
</table>

| Sayfa | Seçenekler |
| --- | --- |
| **Müzik** | Kaynak seçimi, duraklatınca davranış, sağ tarafta ses çubukları veya kalan süre, vurgu rengi, arka plan ışıması |
| **AirPods** | Küçük veya ayrıntılı görünüm, halka veya yüzde göstergesi, ekranda kalma süresi |
| **Dosya Rafı** | AirDrop kutusu, dışarı sürüklenen dosyanın raftan kalkması, küçük raf simgesi |
| **Görünüm** | Genişlik ve yükseklik, kenar çizgisi, gölge, animasyon karakteri ve hızı |
| **Etkileşim** | Üzerine gelince veya tıklayınca büyüme, bekleme süresi, kaydırarak şarkı değiştirme, dokunsal titreşim |
| **Genel** | Girişte başlatma, menü çubuğu simgesi, tam ekranda gizleme, sıfırlama |

## Kurulum

**Gerekenler:** macOS 14 veya üzeri, çentikli bir MacBook ve Xcode.

```bash
git clone https://github.com/berkecftc/NotchIsland.git
cd NotchIsland
./build.sh
mv NotchIsland.app /Applications/
open /Applications/NotchIsland.app
```

İlk açılışta macOS, Spotify veya Apple Music'i kontrol etmek için izin ister. Oynatma düğmeleri ve ileri sarma bu izne bağlıdır.

`build.sh`, anahtar zincirinde bir kod imzalama sertifikası varsa uygulamayı onunla imzalar; böylece verilen izinler güncellemelerden sonra da korunur. Sertifikanın adını `SIGN_IDENTITY` ile verebilirsin. Sertifika yoksa uygulama geçici imzayla yine çalışır.

```bash
SIGN_IDENTITY="Sertifikamın Adı" ./build.sh
```

## Nasıl çalışır?

| Konu | Yaklaşım |
| --- | --- |
| **Müzik algılama** | Oynatıcıların yayınladığı sistem bildirimleri dinlenir; arka planda sürekli sorgulama yapılmaz. |
| **AirPods algılama** | Ses sistemine eklenen yeni aygıtlar izlenir; Bluetooth taraması yapılmaz. |
| **Dosya algılama** | Sürükleme panosu yalnızca imleç çentiğe yakınken okunur; ek izin gerekmez. |
| **Animasyon** | Boyut, köşe ve içerik aynı yay (spring) hareketine bağlıdır. "Hareketi azalt" ayarına uyar. |
| **Performans** | Ses çubukları Core Animation'da yürür; ada küçükken işlemci kullanımı %0,1'in altındadır. |
| **Gizlilik** | Hesap veya analitik yoktur. Tek ağ isteği, Spotify kapaklarını Spotify'dan indirmek içindir. |

<details>
<summary><b>Kod yapısı</b></summary>

| Dosya | Görevi |
| --- | --- |
| `Players.swift`, `NowPlaying.swift` | Ne çaldığını izler, oynatıcıyı kontrol eder |
| `AirPods.swift` | AirPods bağlantısını ve şarjını algılar |
| `Shelf.swift`, `ShelfView.swift` | Dosya rafı, AirDrop ve sürükleme algılama |
| `DropImporter.swift` | Tarayıcı ve Fotoğraflar'dan gelen içeriği dosyaya çevirir |
| `IslandController.swift` | Adanın ne zaman görüneceğine karar verir, pencereyi ve imleci yönetir |
| `IslandModel.swift` | Durumlar, ölçüler, animasyon yayları ve çentik biçimi |
| `IslandView.swift`, `AirPodsView.swift`, `BarsView.swift` | Görünüm |
| `Preferences.swift`, `SettingsView.swift` | Tercihler ve ayarlar penceresi |
| `scripts/make-icon.swift` | Uygulama simgesini çizer |

</details>

## Lisans

[MIT](LICENSE)

<sub>NotchIsland'ın Apple veya Spotify ile bir bağlantısı yoktur. AirPods, Apple Music, MacBook ve Dynamic Island, Apple Inc.'in ticari markalarıdır.</sub>

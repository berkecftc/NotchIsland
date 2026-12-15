# NotchIsland

MacBook çentiğini iPhone'daki Dynamic Island'a çeviren küçük bir macOS uygulaması. Yalnızca iki durumda görünür: **müzik çalarken** ve **AirPods bağlandığında**.

## Özellikler

- Spotify ve Apple Music desteği; kapak, şarkı bilgisi, ileri sarma ve oynatma düğmeleri
- AirPods bağlanınca kulaklık ve kutu şarjını gösteren bildirim (Bluetooth izni istemez)
- Yay (spring) tabanlı animasyonlar
- Canlı önizlemeli ayarlar penceresi: boyut, renk, kenar çizgisi, animasyon karakteri ve hızı, büyütme hareketi, bekleme süreleri

Ayarlara adaya sağ tıklayarak ya da uygulamayı yeniden açarak ulaşılır.

## Derleme

macOS 14 veya üzeri, çentikli bir MacBook ve Xcode gerekir.

```bash
./build.sh
```

Oluşan `NotchIsland.app` dosyasını Uygulamalar klasörüne taşıyıp aç.

## Kod yapısı

| Dosya | Görevi |
| --- | --- |
| `Players.swift`, `NowPlaying.swift` | Ne çaldığını izler, oynatıcıyı kontrol eder |
| `AirPods.swift` | AirPods bağlantısını ve şarjını algılar |
| `IslandController.swift` | Adanın ne zaman görüneceğine karar verir, pencereyi ve imleci yönetir |
| `IslandModel.swift` | Durumlar, ölçüler, animasyon yayları ve çentik biçimi |
| `IslandView.swift`, `AirPodsView.swift`, `BarsView.swift` | Görünüm |
| `Preferences.swift`, `SettingsView.swift` | Tercihler ve ayarlar penceresi |

Ayar fikirlerinde [DynamicNotch](https://github.com/jackson-storm/DynamicNotch) projesinden esinlenildi; kod bağımsız yazıldı.

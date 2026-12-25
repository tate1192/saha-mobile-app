# Saha Mobile App (Flutter)

Softteknik saha operasyon uygulamasının Flutter istemcisi. Odoo 19 tarafındaki
`field_operation_mobile_api` modülünün `/api/mobile/v1` uçlarıyla konuşur: giriş,
iş listesi/detayı, durum geçişleri, şema güdümlü form doldurma, imza ve
çevrimdışı kuyruk.

> Bu repo **iskelet değil**: işlevsel bir istemcidir. Foto/konum (media/GPS)
> uçları henüz istemcide yok; o kısım backend tarafında da "sıradaki adım".

## Durum

- Flutter 3.50.1 / Dart 3.14 (stable), `flutter analyze` ve `flutter test` temiz
- Platformlar: Android + iOS · Paket adı: `com.softteknik.saha`
- Kapsamlı birim/widget testleri (`test/`) · CI: `analyze` + `test` + APK artifact
- Giriş ekranında kurulu sürüm etiketi (`--dart-define=APP_VERSION=1.0.<commit>`)
- Kimlik doğrulama: Odoo kullanıcısı + Bearer token. Access token 12 saat,
  refresh token 30 gün; sunucu yalnızca SHA-256 özetini saklar, istemci
  token'ları `flutter_secure_storage` (Keychain / EncryptedSharedPreferences)
  içinde tutar.

## Neler var

| Özellik | Uç |
|---|---|
| Giriş (sunucu + e-posta + şifre), oturum geri yükleme, çıkış sonrası giriş bilgisi hatırlama ("Şifremi hatırla") | `POST /auth/login`, `POST /auth/refresh`, `POST /auth/logout` |
| İşlerim listesi, yenile, durum geçişi | `GET /jobs`, `POST /jobs/{id}/status` |
| İş detayı: müşteri, servis adresi, kontak (ad/tel/e-posta), yol tarifi (koordinat öncelikli), ekip, açıklama ("Yapılacak iş"), "Yapılan iş" (solution) yazma/kaydetme | `GET /jobs/{id}`, `POST /jobs/{id}` |
| Şemadan üretilen form: metin/sayı/tarih (bitiş tarihi dâhil)/seçim/boolean, satırlar, lookup | `GET /forms/{id}`, `POST /forms/{id}`, `GET /meta/lookup` |
| İmza (eklentisiz `CustomPaint` pad → PNG base64) | `POST /forms/{id}/signature` |
| Form tamamlama | `POST /forms/{id}/complete` |
| Çevrimdışı kuyruk (outbox) | cihazda `shared_preferences` |
| Açık/koyu/sistem teması, kalıcı seçim | `shared_preferences` |
| Girişte kurulu sürüm numarası, iOS'ta düz HTTP sunucu desteği | `lib/core/version.dart`, `Info.plist` |
| İş/form sürümü (`write_date`) ile çakışma koruması | `X-Expected-Write-Date` |
| Push bildirimleri (iş atama/iptal; dokununca iş detayı açılır; çıkışta kayıt silinir) | `POST /device/push`, `POST /device/push/unregister` |

### Çevrimdışı davranış

Şebeke yokken "Başladım/Bitirdim", form kaydı, imza ve tamamlama cihazda
kuyruğa alınır; kart/ekran hemen güncellenir ve "Gönderim bekliyor" gösterilir.
Kuyruk en eski önce; uygulama açılışında, iş listesine dönüşte, yenilemede ve
uygulama öne geldiğinde gönderilir. Sunucunun kalıcı reddi (400/403/404/409/422)
kuyruktan düşer; 401/408/429, 5xx ve ağ hatasında kayıt korunur. Kuyruk
kullanıcıya bağlıdır: çıkış yapıp başka bir kullanıcı giren cihazda önceki
kullanıcının yazmaları gönderilmez.

> **Çakışma (optimistic concurrency):** iş/form yanıtlarındaki `write_date`
> ham hâliyle saklanır; canlı kaydet / imza / tamamla / durum yazmalarında
> `X-Expected-Write-Date` olarak geri gönderilir. Ofis kaydı o arada
> değiştirmişse backend **409 `CONFLICT`** + `error.details.current` döner;
> istemci bunu `ApiException.details` ile alır, ekran yenilenip kullanıcı
> bilgilendirilir. Başarılı her yazma sunucunun yeni `write_date`'i ile
> ekranı günceller, böylece ardışık yazmalar bayat sürüm göndermez.
>
> **Çevrimdışı tekrar gönderimde bu başlık bilinçli olarak gönderilmez**: 409
> kuyruğu sonsuza dek bloke eder ya da çalışanın verisini düşürür. Offline
> çakışma çözüm ekranı ayrı bir iş; şu an replay son yazma kazanır.
>
> Backend tarafındaki idempotency (`X-Client-Request-Id`) ve 409 desteği
> `tate1192/saha#112`'de.

### Push bildirimleri

Firebase Cloud Messaging (HTTP v1) ile çalışır; Firebase projesi `odoo-saha`,
Android paketi `com.softteknik.saha` (`android/app/google-services.json` —
herkese açık istemci yapılandırması, repoya girer). Service account anahtarı
uygulamada değil, yalnızca Odoo'daki `field_operation.push.service_account`
parametresindedir.

- İlk açılışta bildirim izni istenir; izin verilince FCM bu kurulumu **Firebase
  Installation ID (FID)** ile kaydeder (`firebase_messaging` ≥ 17, manifestte
  `firebase_messaging_installation_id_enabled=true`). Eleman izni önce
  reddedip sonra sistem ayarlarından verirse uygulama öne gelince kayıt
  kendiliğinden tamamlanır (yeniden başlatma gerekmez).
- Arka plan mesaj işleyicisi `main()` içinde `runApp`'ten önce kaydedilir.
- Girişten sonra ve FID her değiştiğinde FID `/device/push`'a yüklenir
  (`target_type: "fid"`, `platform`, `app_version`, `device_name` = telefon
  modeli/cihaz adı); çıkışta `/device/push/unregister` ile silinir.
- Uygulama öndeyken FCM kendi bildirimini göstermez; `saha_jobs` kanalına
  yerel bildirim basılır (`flutter_local_notifications`, küçük ikon
  `res/drawable/ic_stat_saha.xml` beyaz silueti).
- Bildirime dokunmak (önde/arka planda/soğuk açılış) ilgili işin detayını
  açar; oturum yoksa girişten sonra açılır.
- iOS: `Info.plist` hazır; Firebase'de iOS uygulaması + `GoogleService-Info.plist`
  + APNs anahtarı eklenince çalışır (o zamana kadar `PushService.start()`
  yapılandırma yoksa sessizce devre dışı kalır).

## Mimari

```
lib/
  main.dart                 # SahaApp, tema + oturum, lifecycle
  core/
    api/
      mobile_api.dart       # /api/mobile/v1 istemcisi, hata eşleme, timeout
      models.dart           # Session, Job, JobPage
      form_models.dart      # form şeması / değerleri
    offline/outbox.dart     # kuyruk, yeniden gönderim, kalıcı/red ayrımı
    push/
      push_registration.dart # PushRegistration arayüzü (Firebase'siz sözleşme)
      push_service.dart     # FCM: izin, FID kaydı, ön plan bildirimi, dokunma
  features/
    auth/                   # AuthController, LoginScreen, SecureSessionStore,
                            # SecureLoginProfileStore (hatırlanan giriş bilgileri)
    jobs/                   # JobsScreen, JobDetailScreen
    forms/                  # FormScreen, SignaturePad
  theme/                    # AppColors, AppTheme, ThemeController, ThemeButton
test/                       # birim/widget testleri (API, akış, ekran, tema, outbox, push)
```

`MobileApiBase` arayüzü sayesinde ağ katmanı testlerde `MockClient` / `FakeApi`
ile takas edilir. Ekranlar `AuthController`'ı (ChangeNotifier) dinler; ayrı bir
state yönetim paketi yok.

## Backend

- Repo: `tate1192/saha` · Modül: `field_operation_mobile_api`
- **Modül `19.0` dalında; `main` dalında yok.** Dağıtımda doğru dala bakın.
- Uçlar, `{"ok": true, "data": ...}` zarfı ve
  `{"ok": false, "error": {"code", "message"}}` hata gövdesi istemciyle ortaktır.
- `/home/tate/dev/saha/docs/api.md` bir **taslaktır** ve uygulanan modülden
  farklı uçlar (`/bootstrap`, `PUT /forms/{id}`, `/forms/{id}/sign`, `/sync`)
  içerir; sözleşme olarak kullanılmamalıdır.

## Çalıştırma

```bash
flutter pub get
flutter analyze
flutter test
flutter run                       # bağlı cihaz/emülatör
flutter build apk --release        # INTERNET izni ana manifestte
flutter build apk --debug
```

CI (`.github/workflows/flutter.yml`): `flutter analyze`, `flutter test`, ardından
commit sayısından üretilen `versionCode` ile **release / arm64** APK derleyip
14 gün artifact olarak yükler; aynı numara `--dart-define=APP_VERSION` ile
uygulamaya da geçer. Sabit imza anahtarı `SAHA_KEYSTORE_B64`,
`SAHA_KEYSTORE_PASSWORD`, `SAHA_KEY_ALIAS`, `SAHA_KEY_PASSWORD`
secret'larından gelir; tanımlı değilse debug anahtarıyla imzalanır (üzerine
kurulum bu yüzden bozulabilir). Şu an CI yalnızca Android derler; iOS
derlemesi/CI kontrolü yok.

iOS tarafında `Info.plist` içinde ATS genel istisnası var: sunucu adresi
kullanıcı tarafından girildiği ve kurum içi Odoo'lar çoğunlukla düz HTTP
kullandığı için alan bazlı istisna tanımlanamıyor. TLS destekleyen sunucularda
`normalizeBaseUrl` zaten `https` kullanır.

## İlgili repolar

- `tate1192/saha` — Odoo 19 modülleri; tek gerçek bağımlılık.
- `tate1192/saha-mobile-pwa` — eski Expo/React Native istemci, hâlâ
  mobil.truncservis.com'da PWA olarak canlı. Bu repoyla kod/API bağımlılığı yok;
  yalnızca davranış referansı. Flutter istemci oturunca emekliye ayrılacak.

## Eksikler / yol haritası

- Foto/ek yükleme (`/media`) ve konum (`/gps/ping`): istemcide paket/uç yok
- Çevrimdışı kuyruk için çakışma çözüm ekranı (409'da iki sürümü gösterip
  kullanıcıya seçtirme); şu an offline replay'de son yazma kazanır
- Release AAB ve iOS derlemesinin CI'a eklenmesi
- iOS push: Firebase'de iOS uygulaması + `GoogleService-Info.plist` + APNs anahtarı

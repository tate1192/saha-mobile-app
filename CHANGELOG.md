# Changelog

## Geliştirme (1.0.0+1 sonrası)

- **İş detayı iş odaklı:** "Formlar" bölümü ve `GET /jobs/{id}/forms` çağrısı iş detayından çıkarıldı (form akışı `saha-forms-mobile-app`'te; forms yetkisi olmayan saha elemanında bu çağrı 403 dönüp açıklama/çözümün hiç gelmemesine yol açıyordu). Detay artık sadece `GET /jobs/{id}` ile yükleniyor; "Yapılacak iş" (description) her zaman görünür, "Yapılan iş" (solution) düzenlenebilir alan + Kaydet (`POST /jobs/{id}`, `X-Expected-Write-Date`; 409'da sayfa yenilenir; çevrimdışıysa `jobSave` kuyruğa girer ve bağlantı gelince gönderilir). Kapanmış işte alan salt okunur.
- **Açılış donması düzeltmesi (1.0.26):** `PushService` yapıcısı `FirebaseMessaging.instance`'ı `main()` içinde, `runApp`'ten ve `Firebase.initializeApp()`'ten önce okuyordu; plugin `Firebase.app()` istediği için `core/no-app` fırlatıyor, uygulama splash/logoda kalıyordu. `FirebaseMessaging.instance` artık `start()` içinde `Firebase.initializeApp()` sonrası alınıyor; yapıcı Firebase'siz kurulabiliyor (regresyon testi `PushService startup`).
- **Push sağlamlaştırma:** bildirim izni reddedilip sonra sistem ayarlarından
  verilirse `PushService.start()` artık erken dönmüyor; dinleyiciler izin
  kapısından önce bağlanıyor ve uygulama öne her gelişinde izin yeniden
  kontrol edilip FID kaydı tamamlanıyor (`AppLifecycleListener`).
  `onBackgroundMessage` `main()` içinde `runApp`'ten önce kaydediliyor.
  Bildirim küçük ikonu launcher yerine beyaz siluet (`res/drawable/
  ic_stat_saha.xml`). `/device/push`'a artık gerçek `device_name` gidiyor
  (`device_info_plus`: Android üretici + model, iOS cihaz adı). README ve
  CHANGELOG'daki eski modül adı `field_operation_mobile_api` olarak düzeltildi.
- **Push bildirimleri (FCM HTTP v1, FID):** Firebase projesi `odoo-saha`
  (`com.softteknik.saha`, `android/app/google-services.json`); izin ilk
  açılışta istenir, kurulum Firebase Installation ID'siyle `/device/push`'a
  kaydedilir (girişte/FID değişince; çıkışta `unregister`). Ön planda
  `saha_jobs` kanalına yerel bildirim (`flutter_local_notifications`), bildirime
  dokununca ilgili iş detayı açılır (oturum yoksa girişten sonra). Service
  account anahtarı yalnız Odoo tarafında (`field_operation_mobile_api`
  `19.0.1.4.1`).
- **Android:** release APK için ana manifeste `INTERNET` izni; CI artık küçük
  arm64 release paketi üretiyor ve `--dart-define=APP_VERSION` ile sürüm
  numarasını uygulamaya geçiriyor. Giriş ekranında kurulu sürüm görünüyor.
- **Oturum:** `/auth/refresh` + `/auth/logout`, 401'de otomatik yenileme ve
  tek seferlik tekrar deneme; veritabanı seçimi (`X-Odoo-Database`) korunuyor.
- **Çevrimdışı kuyruk:** 401/408/429 artık kuyruktan düşmüyor (veri kaybı
  düzeldi), kuyruk kullanıcıya bağlandı, eşzamanlı flush'a karşı koruma ve
  her tekrar gönderimde `X-Client-Request-Id` idempotency anahtarı eklendi.
  İmza ve form tamamlama da artık çevrimdışı kuyruğa giriyor.
- **Form/iş ekranları:** ilişkisel ve tarih alanları kaydediliyor, iş listesi
  sayfalanıyor, Odoo'nun `Z`'siz UTC tarihleri doğru okunuyor.
- **iOS:** `CFBundleDisplayName` "Saha" ile eşitlendi; kurum içi düz HTTP Odoo
  sunucuları için ATS istisnası eklendi.
- **Çakışma koruması:** iş/form yanıtlarındaki `write_date` saklanıp canlı
  yazmalarda `X-Expected-Write-Date` olarak gönderiliyor; 409 `CONFLICT`
  yanıtının `error.details`'i ayrıştırılıyor. `tate1192/saha#112` ile uçtan uca.
- **CI:** `--enforce-lockfile`, `dart format` kapısı ve test kapsam raporu.
- **Dokümantasyon:** README gerçek duruma çekildi.
- **Giriş hatırlama:** çıkış yaptıktan sonra sunucu adresi, e-posta ve
  veritabanı boş gelmiyor; "Şifremi hatırla" işaretlenirse şifre de platform
  keystore'unda saklanıp bir sonraki girişte otomatik dolduruluyor (Chrome
  mantığı). Farklı sunucuya geçince hatırlanan şifre otomatik temizleniyor.
- **409 çakışma ekranı (#16):** canlı yazmada ofis kaydı değiştiyse
  `ApiException.isConflict` yakalanıp `error.details.current` ile
  karşılaştırma ekranı açılıyor: yalnızca **farklı** alanlar listeleniyor,
  alan alan "Benimki / Ofisinki" seçiliyor, seçim sonrası taze `write_date`
  ile otomatik tekrar kaydediliyor. Değer farkı yoksa ekran hiç açılmadan
  sessizce yenilenir; iş durumu çakışmasında sayfa tazelenip aksiyon tek
  dokunuşta kalıyor. Normal akışa hiçbir ekstra adım eklenmiyor.
- **İş bilgisi kartı:** eleman artık **Müşteri**, **Servis Adresi** ve
  **Kontak** (ad/telefon/e-posta) bilgilerini ayrı başlıklarla görüyor.
  `Job.fromJson` sunucunun ayrı `address` (street/district/city) ve `contact`
  bloklarını da ayrıştırıyor; eski şekilli (`customer.address`) yanıtlar
  çalışmaya devam ediyor. Yol tarifi koordinat varsa onu, yoksa adres
  metnini kullanıyor; arama kontakt telefonunu tercih ediyor.
- **Giriş hatırlama sertleştirmesi (#18):** login ekranına "Kayıtlı girişi
  sil" aksiyonu eklendi (paylaşılan telefonda bir sonraki eleman boş formla
  başlar; açık oturuma dokunmaz). Bozuk kayıtlar artık açılışta çökme değil
  sessizce silinip `null` döner: `LoginProfileStore.read()` ve
  `SessionStore.read()` tip kontrolleriyle `on Object` yakalar.
- **Form girişi:** `end_date` (bitiş tarihi) `_hidden` listesinden çıkarıldı;
  sunucu `readonly` göndermediği sürece eleman artık bitiş tarihini görüp
  seçebiliyor ve kaydedebiliyor (önceden alan tamamen gizliydi, girilemezdi).
  İmza sayfasında "Personel" sekmesine geçince elemanın adı otomatik doluyor.
  İmza akışı, şike#16'nın yorumuna göre **önce kaydet → sonra imzala**
  sırasında: `_save` sonucu kontrol edilir, başarısızsa imza alınmaz (aksi
  halde imzanın bump'lediği `write_date` ile eski damga 409 üretiyordu).

## 1.0.0+1

İlk işlevsel sürüm (`main`, 9 commit / 6 PR):

- Odoo `field_operation_mobile` `/api/mobile/v1` istemcisi; Bearer token,
  güvenli oturum saklama, hata eşleme ve UTF-8 çözümleme
- İşlerim listesi, iş detayı, durum geçişleri; telefon arama ve yol tarifi
- Sunucu şemasından üretilen form ekranı, satır düzenleme, lookup, imza pad'i
- Çevrimdışı kuyruk (outbox) ve optimistic arayüz
- Açık/koyu/sistem teması, kalıcı tema seçimi
- GitHub Actions: `flutter analyze`, `flutter test`, APK artifact; sabit imza
  anahtarı ve commit sayısından `versionCode`

Ayrıntılar ve güncel durum için `README.md`'ye bakın.

# Efe'nin Anıları

Fotoğraf ve video anılarımı paylaştığım, ziyaretçilerin yorum bırakabildiği kişisel site.

**Teknolojiler:** React 19, Vite, React Router, Supabase (veritabanı, dosya depolama, kimlik doğrulama), Vercel

## Sayfalar

| Adres | Açıklama |
|:--|:--|
| `/` | Fotoğraf galerisi ve yorumlar |
| `/videolar` | Video galerisi |
| `/admin/login` | Yönetici girişi |
| `/admin` | Yorum onaylama/silme, fotoğraf ve video yönetimi |

## Kurulum

```bash
git clone https://github.com/kahraman-efe/efeninanilari
cd efeninanilari
npm install
cp .env.example .env   # Supabase bilgilerini doldur
npm run dev
```

## Supabase güvenlik ayarları

Sitedeki Supabase anahtarı herkese açıktır (tarayıcıda görünür). Bu normaldir; verileri
koruyan şey veritabanındaki **RLS (Row Level Security) politikalarıdır**. Bu yüzden aşağıdaki
adımlar zorunludur:

1. **Politikaları kur:** Supabase panelinde *SQL Editor* → [`supabase/guvenlik.sql`](supabase/guvenlik.sql)
   dosyasının içeriğini yapıştır → *Run*. Betik tekrar çalıştırılabilir.
2. **Kendini admin yap:** Aynı dosyanın en altındaki 7. bölümde e-postanı yazıp sadece o
   satırları çalıştır. Ardından sitede çıkış yapıp tekrar giriş yap.
3. **Yeni kayıtları kapat:** *Authentication → Sign In / Providers* → **Allow new users to sign up**
   seçeneğini kapat. Sitede kayıt formu yok; açık kalırsa herkes API üzerinden hesap açabilir.

Bu ayarlarla:

- Admin yetkisi kullanıcının değiştiremediği `app_metadata.is_admin` alanından okunur.
- Yorum, fotoğraf ve videoları sadece admin ekleyip silebilir; storage'a sadece admin yükleyebilir.
- Ziyaretçiler sadece onaylanmış yorumları görür; gönderilen yorumlar onay bekler.
- Yorumlarda uzunluk sınırı ve aynı IP'den 10 dakikada en fazla 3 yorum sınırı vardır
  (IP adresi açık olarak saklanmaz). Formda ayrıca bot tuzağı ve 30 saniyelik bekleme vardır.

## Yayınlama

Vercel'e bağlıdır; `main` dalına her push'ta otomatik yayınlanır. Ortam değişkenleri
(`VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY`) Vercel proje ayarlarında tanımlanır.

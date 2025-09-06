#!/usr/bin/env bash
# clean-yoast-hacklinks.sh
# Güvenli temizlik: yoast-schema.com içeren <a> linklerini ve çıplak URL'leri temizler.
# Özellikler:
# - Tam klasör yedeği (tar.gz) + değiştirilen dosyaların ayrı kopyası
# - Dry-run (deneme) modu
# - Günlük (log) ve diff kaydı
# Kullanım:
#   chmod +x clean-yoast-hacklinks.sh
#   ./clean-yoast-hacklinks.sh /path/to/webroot         # gerçek temizlik
#   DRYRUN=1 ./clean-yoast-hacklinks.sh /path/to/webroot # sadece deneme (dosya değiştirmez)

set -euo pipefail

TARGET_DIR="${1:-/var/www/vhosts/domain.com/httpdocs}"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
WORK_DIR="$(pwd)"
OUT_DIR="$WORK_DIR/yoast_clean_$TIMESTAMP"
LOG_FILE="$OUT_DIR/scan.log"
DIFF_FILE="$OUT_DIR/changes.diff"
MOD_BACKUP_DIR="$OUT_DIR/modified_files_backup"
FULL_BACKUP_TAR="$OUT_DIR/full_backup_${TIMESTAMP}.tar.gz"

# İstediğin dosya uzantılarını burada ayarla
EXTENSIONS="php|phtml|html|htm|js|txt|twig|tpl"

# Hariç tutmak istediklerin (boşlukla ayır)
EXCLUDES="node_modules vendor .git cache tmp logs storage .well-known"

# Dry-run modu (DRYRUN=1 ile aktif)
DRYRUN="${DRYRUN:-0}"

mkdir -p "$OUT_DIR" "$MOD_BACKUP_DIR"

echo ">>> Hedef dizin: $TARGET_DIR"
if [[ ! -d "$TARGET_DIR" ]]; then
  echo "HATA: $TARGET_DIR dizini bulunamadı." >&2
  exit 1
fi

echo ">>> Tam dizin yedeği alınıyor: $FULL_BACKUP_TAR"
# Büyük dizinlerde biraz sürebilir; istersen bu satırı yoruma alabilirsin.
tar -czf "$FULL_BACKUP_TAR" -C "$(dirname "$TARGET_DIR")" "$(basename "$TARGET_DIR")"

echo ">>> Taranacak uzantılar: $EXTENSIONS"
echo ">>> Hariç tutulacak dizinler: $EXCLUDES"

# find komutu için -prune kuralları oluştur
PRUNE_ARGS=()
for EX in $EXCLUDES; do
  PRUNE_ARGS+=( -path "$TARGET_DIR/$EX" -prune -o )
done

echo ">>> Dosyalar taranıyor ve yoast-schema.com içerenler listeleniyor..."
# Aday dosyaları bul
mapfile -t CANDIDATES < <(
  find "$TARGET_DIR"     \( "${PRUNE_ARGS[@]}" -false \) -o     -type f -regextype posix-extended -regex ".*\.($EXTENSIONS)$" -print   | LC_ALL=C sort
)

# İçinde geçenleri filtrele (büyük/küçük harf duyarsız, ikili dosyaları atla)
> "$LOG_FILE"
MATCHED_FILES=()
for f in "${CANDIDATES[@]}"; do
  if grep -Iqi "yoast-schema\.com" "$f"; then
    MATCHED_FILES+=("$f")
    echo "$f" >> "$LOG_FILE"
  fi
done

COUNT="${#MATCHED_FILES[@]}"
echo ">>> Etkilenen dosya sayısı: $COUNT"
[[ $COUNT -eq 0 ]] && { echo "Bulgu yok. Çıkılıyor."; exit 0; }

if [[ "$DRYRUN" == "1" ]]; then
  echo ">>> DRY-RUN aktif. Aşağıdaki dosyalar TEMİZLENECEK ancak şu an DEĞİŞTİRİLMEYECEK:"
  cat "$LOG_FILE"
  echo "Deneme modunu kapatmak için: unset DRYRUN; veya DRYRUN=0"
  exit 0
fi

echo ">>> Dosyalar yedekleniyor ve temizleniyor..."
# Çok satırlı <a> etiketlerini de yakalamak için perl -0777 kullanıyoruz.
# Kurallar:
# 1) yoast-schema.com içeren <a ...>...</a> bloklarını komple KALDIR
# 2) Kalan çıplak yoast-schema.com URL'lerini temizle
# 3) “hacklink al” gibi özel anchor metinlerini de kaldır (varsa)

> "$DIFF_FILE"
for f in "${MATCHED_FILES[@]}"; do
  # Orijinal dosyayı yedekle (aynı dizin yapısını koruyarak MOD_BACKUP_DIR altına kopyala)
  REL_PATH="${f#"$TARGET_DIR"/}"
  DEST_DIR="$(dirname "$MOD_BACKUP_DIR/$REL_PATH")"
  mkdir -p "$DEST_DIR"
  cp -a "$f" "$DEST_DIR/"

  # Temizlik (in-place)
  perl -0777 -i -pe '
    # 1) yoast-schema.com içeren <a>...</a> bloklarını tamamen sil
    s{<a\b[^>]*href=["\']https?://(?:www\.)?yoast-schema\.com/[^>]*>.*?</a>}{}gis;

    # 1b) yoast-schema.com içeren ama kapatma etiketi başka satırda da olsa sil
    s{<a\b(?:(?!</a>).)*?href=["\']https?://(?:www\.)?yoast-schema\.com/.*?</a>}{}gis;

    # 2) Çıplak yoast-schema.com URL kalıntılarını sil
    s{https?://(?:www\.)?yoast-schema\.com/\S*}{}gis;

    # 3) “hacklink al” sabit metni varsa kaldır (HTML kaçışları dahil)
    s{hacklink\s*al}{}gis;
  ' "$f"

  # Değişiklik diff'ini kaydet
  diff -u "$DEST_DIR/$(basename "$f")" "$f" >> "$DIFF_FILE" || true
done

echo ">>> Temizlik tamamlandı."
echo "Raporlar:"
echo " - Bulunan dosyalar: $LOG_FILE"
echo " - Değişiklikler (diff): $DIFF_FILE"
echo " - Değiştirilen dosyaların tek tek yedekleri: $MOD_BACKUP_DIR"
echo " - Tam klasör yedeği: $FULL_BACKUP_TAR"

echo ">>> Ek güvenlik önerileri:"
echo " - Tüm eklenti/temaları ve CMS çekirdeğini güncelle."
echo " - Yönetici, FTP/SFTP ve DB şifrelerini değiştir (uzun + rastgele)."
echo " - wp-config.php / .env gibi dosyalarda beklenmeyen satırlar var mı kontrol et."
echo " - Güvenlik eklentisiyle (Wordfence/iThemes) tarama yap."
echo " - Search Console > Güvenlik & Manuel işlemler’i kontrol et."

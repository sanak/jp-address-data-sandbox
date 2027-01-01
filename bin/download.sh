#!/usr/bin/env bash
# Usage: bin/download.sh [ksj] [isj] [estat] [jusho] (default: all)

set -ex -o pipefail

SCRIPT_DIR=$(cd $(dirname $0); pwd)
DATA_TMP_DIR=$SCRIPT_DIR/../data-tmp

# Download to a temporary file first, so that a failed download is never
# mistaken for a completed one on the next run.
fetch() {
  local url=$1 out=$2
  if [ ! -s "$out" ]; then
    wget --tries=5 --timeout=60 --waitretry=10 --retry-connrefused \
      --retry-on-http-error=429,500,502,503,504 \
      "$url" -O "${out}.part"
    mv "${out}.part" "$out"
  fi
}

################################################################################
# ksj (国土数値情報) - 行政区域 2026 for administrative city boundary polygon
# Link: https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N03-2026.html
# Reference: https://github.com/open-geocoding/open-reverse-geocoder-ja/blob/main/bin/download.sh
download_ksj() {
  cd $DATA_TMP_DIR
  mkdir -p ksj
  cd ksj
  KSJ_ZIP_FNAME=N03-20260101_GML.zip
  KSJ_OUT_FNAME=admin-boundary.shp
  if [ ! -e $KSJ_OUT_FNAME ]; then
    fetch "https://nlftp.mlit.go.jp/ksj/gml/data/N03/N03-2026/${KSJ_ZIP_FNAME}" "$KSJ_ZIP_FNAME"
    mkdir -p tmp
    unzip -o $KSJ_ZIP_FNAME -d tmp
    ogr2ogr -f "ESRI Shapefile" \
      -lco ENCODING=UTF-8 \
      -oo ENCODING=UTF-8 \
      $KSJ_OUT_FNAME \
      "tmp/N03-20260101.shp"
    rm -rf tmp
  fi
}

################################################################################
# isj (位置参照情報)
# - 大字・町丁目レベル 2025 for town representative point
# - 街区レベル 2025 for block representative point
# Links:
# - https://nlftp.mlit.go.jp/isj/index.html
# - https://nlftp.mlit.go.jp/isj/dls/form/19.0b.html
# - https://nlftp.mlit.go.jp/isj/dls/form/24.0a.html
# Reference: https://github.com/ypresto/imi-enrichment-address/blob/master/tools/download.sh
download_isj() {
  cd $DATA_TMP_DIR
  mkdir -p isj
  cd isj

  ISJ_TOWN_VERSION=19.0b # 2025 大字・町丁目レベル
  ISJ_TOWN_OUT_FNAME=town-point.csv
  if [ ! -e $ISJ_TOWN_OUT_FNAME ]; then
    ISJ_TOWN_PART_FNAME=$ISJ_TOWN_OUT_FNAME.part
    mkdir -p town
    echo '"都道府県コード","都道府県名","市区町村コード","市区町村名","大字町丁目コード","大字町丁目名","緯度","経度","原典資料コード","大字・字・丁目区分コード"' > $ISJ_TOWN_PART_FNAME
    for no in `seq -w 1000 1000 47000` ; do
      zip="${no}-${ISJ_TOWN_VERSION}.zip"
      fetch "https://nlftp.mlit.go.jp/isj/dls/data/${ISJ_TOWN_VERSION}/${zip}" "town/${zip}"
      # unzip only town level csv
      unzip -p "town/${zip}" '*.[cC][sS][vV]' | iconv -f CP932 -t utf8 | tail -n +2 >> $ISJ_TOWN_PART_FNAME
      # append new line if not exists
      if [ -n "$(tail -c1 $ISJ_TOWN_PART_FNAME)" ]; then
        echo >> $ISJ_TOWN_PART_FNAME
      fi
    done
    mv $ISJ_TOWN_PART_FNAME $ISJ_TOWN_OUT_FNAME
  fi

  ISJ_BLOCK_VERSION=24.0a # 2025 街区レベル
  ISJ_BLOCK_OUT_FNAME=block-point.csv
  if [ ! -e $ISJ_BLOCK_OUT_FNAME ]; then
    ISJ_BLOCK_PART_FNAME=$ISJ_BLOCK_OUT_FNAME.part
    mkdir -p block
    echo '"都道府県名","市区町村名","大字・丁目名","小字・通称名","街区符号・地番","座標系番号","Ｘ座標","Ｙ座標","緯度","経度","住居表示フラグ","代表フラグ","更新前履歴フラグ","更新後履歴フラグ"' > $ISJ_BLOCK_PART_FNAME
    for no in `seq -w 1000 1000 47000` ; do
      zip="${no}-${ISJ_BLOCK_VERSION}.zip"
      fetch "https://nlftp.mlit.go.jp/isj/dls/data/${ISJ_BLOCK_VERSION}/${zip}" "block/${zip}"
      # unzip only block level csv
      # (fix typo of prefecture name "東京都1" in 24.0a source data)
      unzip -p "block/${zip}" '*.[cC][sS][vV]' | iconv -f CP932 -t utf8 | tail -n +2 \
        | sed 's/^"東京都1",/"東京都",/' >> $ISJ_BLOCK_PART_FNAME
      # append new line if not exists
      if [ -n "$(tail -c1 $ISJ_BLOCK_PART_FNAME)" ]; then
        echo >> $ISJ_BLOCK_PART_FNAME
      fi
    done
    mv $ISJ_BLOCK_PART_FNAME $ISJ_BLOCK_OUT_FNAME
  fi
}

################################################################################
# estat (e-Stat政府統計ポータル) for census town boundary polygon
# - 境界データ/小地域/国勢調査/2020年/小地域（町丁・字等）（JGD2011）/世界測地系緯度経度・Shapefile
# Link:
# - https://www.e-stat.go.jp/gis/statmap-search?page=1&type=2&aggregateUnitForBoundary=A&toukeiCode=00200521&toukeiYear=2020&serveyId=A002005212020&datum=2011
# - https://www.e-stat.go.jp/help/data-definition-information/downloaddata/A002005212020.pdf
download_estat() {
  cd $DATA_TMP_DIR
  mkdir -p estat
  cd estat

  ESTAT_OUT_FNAME=census-boundary.shp
  if [ ! -e $ESTAT_OUT_FNAME ]; then
    mkdir -p zip
    mkdir -p shp
    for no in `seq -w 1 1 47` ; do
      zip="A002005212020DDSWC${no}-JGD2011.zip"
      fetch "https://www.e-stat.go.jp/gis/statmap-search/data?dlserveyId=A002005212020&code=${no}&coordSys=1&format=shape&downloadType=5&datum=2011" "zip/${zip}"
      unzip -jo "zip/${zip}" -d shp
      append_option=""
      if [ "${no}" != "01" ]; then
        append_option="-update -append"
      fi
      ogr2ogr -f "ESRI Shapefile" \
        -lco ENCODING=UTF-8 \
        -oo ENCODING=CP932 \
        ${append_option} \
        $ESTAT_OUT_FNAME \
        "shp/r2ka${no}.shp"
    done
    rm -rf shp
  fi
}

################################################################################
# jusho (住居表示住所) for resident frontage point
# Links:
# - https://www.gsi.go.jp/kihonjohochousa/jukyo_jusho.html
# - https://www.gsi.go.jp/common/000255933.pdf
download_jusho() {
  cd $DATA_TMP_DIR
  mkdir -p jusho
  cd jusho

  JUSHO_OUT_FNAME=resident-point.csv
  if [ ! -e $JUSHO_OUT_FNAME ]; then
    JUSHO_PART_FNAME=$JUSHO_OUT_FNAME.part
    mkdir -p html
    mkdir -p zip
    echo '市区町村コード,町又は字の名称,街区符号,基礎番号,住所コード（可読）,住所コード（数値）,経度,緯度,地図情報レベル' > $JUSHO_PART_FNAME
    for no in `seq -w 1 1 47` ; do
      html="${no}.html"
      fetch "https://saigai.gsi.go.jp/jusho/download/pref/${no}.html" "html/${html}"
    done
    grep -h '.zip">' html/*.html | sed -n 's/.*<a href="\.\.\/data\/\([0-9]\{5\}\.zip\)">.*/\1/p' | while read zip ; do
      fetch "https://saigai.gsi.go.jp/jusho/download/data/${zip}" "zip/${zip}"
      unzip -p "zip/${zip}" '*.[cC][sS][vV]' | tail -n +2 >> $JUSHO_PART_FNAME
      # append new line if not exists
      if [ -n "$(tail -c1 $JUSHO_PART_FNAME)" ]; then
        echo >> $JUSHO_PART_FNAME
      fi
    done
    mv $JUSHO_PART_FNAME $JUSHO_OUT_FNAME
  fi
}

################################################################################
if [ $# -eq 0 ]; then
  set -- ksj isj estat jusho
fi
for target in "$@"; do
  case $target in
    ksj | isj | estat | jusho) ;;
    *)
      echo "Unknown target: $target (available: ksj isj estat jusho)" >&2
      exit 1
      ;;
  esac
done
for target in "$@"; do
  "download_${target}"
done

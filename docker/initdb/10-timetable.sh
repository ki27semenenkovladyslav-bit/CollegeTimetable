#!/usr/bin/env bash
# Виконується entrypoint-ом образу postgres ОДИН раз — при ініціалізації порожнього тому.
# Будує схему БД timetable і генерує дані обсягу TT_SEED_SCALE (small | large | none).
# Скрипт може бути виконаний через "source", тому тут немає exit / set -u.
bash /db/scripts/rebuild.sh "${TT_SEED_SCALE:-small}"

#!/usr/bin/env bash
# SOLUCIÓN DE REFERENCIA. Intenta resolver el laboratorio antes de abrir este archivo.
#
# Avería: el certificado se generó para "localhost" (copiado de un tutorial), no para sitio1.lab.test.
# El cifrado funcionaba, pero ningún cliente que verifique el nombre lo acepta.
#
# Corrección: generar de nuevo el certificado autofirmado con el nombre correcto EN EL SAN
# (subjectAltName). Los navegadores ignoran el CN desde hace años: el nombre debe ir en el SAN.
set -eu
cd "$(dirname "$0")/.."
openssl req -x509 -newkey rsa:2048 -nodes -days 365 \
  -keyout certs/sitio1.key -out certs/sitio1.crt \
  -subj "/CN=sitio1.lab.test" \
  -addext "subjectAltName=DNS:sitio1.lab.test"
# Después hay que recargar Nginx: docker compose exec web nginx -s reload

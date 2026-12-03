# Seguridad y monitoreo

El módulo abre Cacti y Nagios en el navegador y ofrece capturas con tshark y
diagnóstico con Nmap. Está preparado para AlmaLinux.

## Ejecución

Desde la raíz del repositorio:

```bash
bash main.sh
```

Selecciona `4. Seguridad`. Si `gum` no está disponible, el menú principal
ofrece las mismas opciones mediante números.

También puedes abrir el módulo directamente:

```bash
bash seguridad/seguridad.sh
```

Para cargar las funciones sin abrir el menú:

```bash
source config/tienda.conf
source seguridad/seguridad.sh
seguridad_menu
```

Guarda los scripts como UTF-8 con saltos de línea LF.

## Configuración

Confirma los valores de `config/tienda.conf` con el responsable de integración:

| Variable | Uso |
| --- | --- |
| `SUBRED_TIENDA` | Subred IPv4 del laboratorio para descubrir equipos, por ejemplo `192.168.10.0/24`. |
| `INTERFAZ_RED` | Interfaz de captura. Consulta los nombres disponibles con `tshark -D`. |
| `DIR_BACKUP` | Carpeta donde se guardan las capturas; el usuario debe poder crear archivos allí. |

Las direcciones de Cacti y Nagios están definidas directamente en
`seguridad/seguridad.sh` y se abren únicamente con el navegador predeterminado
del escritorio mediante `xdg-open`.

## Opciones

1. **Cacti:** abre directamente `http://192.168.122.117/cacti/` en el navegador.
2. **Nagios:** abre directamente `http://192.168.122.117/nagios/` en el navegador.
3. **tshark:** lista interfaces y captura durante 30 segundos en la interfaz
   configurada. Admite un filtro de captura opcional como `tcp` o
   `host 192.168.10.20`. Guarda un `.pcap` con nombre único en `DIR_BACKUP`.
   Si falla, informa dónde podría quedar un archivo parcial. La captura
   requiere permisos de captura y escritura en el destino.
4. **Nmap:** ofrece descubrimiento de equipos con `-sn` sobre la subred
   configurada y detección de servicios con `-sV` sobre una sola IPv4. No
   realiza un escaneo de todos los puertos. Compara los equipos descubiertos
   con el inventario de autorizados para identificar los que deban revisarse.
5. **Volver:** regresa al menú principal o termina si abriste el módulo solo.

## Dependencias y estado de validación

En AlmaLinux se necesitan `tshark`, `nmap` y las herramientas básicas de
Bash/GNU. Para abrir Cacti y Nagios se requiere una sesión gráfica con
`xdg-utils` y un navegador predeterminado configurado:

```bash
sudo dnf install xdg-utils firefox
xdg-settings set default-web-browser firefox.desktop
```

Ejecuta capturas y escaneos en la red autorizada del laboratorio. Si ejecutas
por SSH sin entorno gráfico, el módulo mostrará la URL para abrirla manualmente.

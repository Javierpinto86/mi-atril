# Mi Atril

Aplicacion Flutter simple para Android y macOS pensada para:

- visualizar partituras con zoom
- clasificarlas por categoria
- organizarlas por carpetas
- agruparlas en playlists
- guardar apuntes rapidos por obra

## Funciones incluidas

- Biblioteca con buscador
- Filtro y gestion de categorias
- Explorador de partituras por carpetas
- Playlists editables
- Alta y edicion de partituras
- Notas persistentes en almacenamiento local
- Selector de archivo para asociar una imagen o PDF
- Vista de detalle con zoom para imagenes
- Lector PDF multipagina dentro de la ficha

## Estructura

- `lib/main.dart`: app completa del MVP

## Como arrancarla

1. Instala Flutter con soporte para Android y macOS.
2. Genera las carpetas de plataforma:

```bash
flutter create . --platforms=android,macos
```

3. Desde este directorio ejecuta:

```bash
flutter pub get
flutter run -d android
```

Para macOS:

```bash
flutter run -d macos
```

## Notas

- La app admite imagenes (`png`, `jpg`, `jpeg`, `webp`) y PDFs (`pdf`).
- Las partituras se pueden clasificar con categorias propias y carpetas logicas.
- Las playlists se guardan junto a la biblioteca en almacenamiento local.

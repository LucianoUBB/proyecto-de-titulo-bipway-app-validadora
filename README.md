# BipWay Validador

Aplicación tablet para choferes/conductores. **Lee** QR y NFC del pasajero, registra subida/bajada automáticamente, gestiona jornada laboral.

**Paradigma:** El pasajero emite → el validador **lee** → el backend procesa el cobro.

## Stack

- **Flutter 3.44+** — Framework multiplataforma
- **Dart 3.12+** — Lenguaje de programación
- **Material 3** — Sistema de diseño UI
- **SQLite (sqflite)** — Persistencia local offline
- **mobile_scanner** — Lectura de códigos QR (cámara frontal)
- **Kotlin nativo** — Lector NFC HCE (MethodChannel)
- **geolocator** — GPS para auto-detección de dirección

## Requisitos previos

- Flutter SDK 3.44 o superior
- Android Studio
- Tablet o teléfono Android (mínimo Android 8.0)
- NFC hardware (para lector NFC nativo)

## Instalación

```bash
cd validador_flutter
flutter pub get
```

## Ejecución

```bash
# Emulador Android
flutter run

# Dispositivo físico
flutter run --release

# Web (solo para pruebas de UI)
flutter run -d chrome
```

## Configuración de red

Editar `lib/config/api_config.dart`:

```dart
class ApiConfig {
  // Emulador Android
  static const String baseUrl = 'http://10.0.2.2:5000';

  // Windows/Web
  static const String baseUrl = 'http://localhost:5000';

  // Dispositivo físico
  static const String baseUrl = 'http://192.168.1.100:5000';
}
```

## Estructura del proyecto

```
validador_flutter/
├── lib/
│   ├── main.dart                    # Entry point
│   ├── config/
│   │   └── api_config.dart          # URL del backend
│   ├── screens/
│   │   ├── login_screen.dart        # Login del chofer
│   │   ├── home_chofer_screen.dart  # Home: QR, NFC siempre activo, jornada, stats
│   │   ├── qr_reader_screen.dart    # ★ Lector QR del pasajero (cámara frontal)
│   │   ├── nfc_reader_screen.dart   # ★ Info NFC (lector siempre activo en home)
│   │   ├── qr_test_screen.dart      # Prueba QR
│   │   └── perfil_chofer_screen.dart # Perfil del chofer
│   ├── services/
│   │   ├── auth_service.dart        # Login/logout, JWT
│   │   ├── chofer_service.dart      # Jornadas, buses, rutas, subida/bajada, simulación
│   │   ├── paso_nodo_service.dart   # Registro offline de nodos
│   │   ├── local_database_service.dart # SQLite local
│   │   ├── nfc_reader_service.dart  # ★ Servicio NFC de alto nivel
│   │   └── nfc_hce_reader_service.dart # ★ Bridge MethodChannel → Kotlin nativo
│   ├── models/                      # Dataclasses
│   └── data/                        # Datos auxiliares
├── android/
│   └── app/src/main/
│       ├── AndroidManifest.xml      # Permisos NFC
│       ├── kotlin/.../
│       │   └── MainActivity.kt      # ★ Lector HCE nativo (IsoDep + AID BipWay)
│       └── res/xml/
│           └── aid_config.xml       # AID para HCE
├── pubspec.yaml                     # Dependencias Flutter
└── test/                            # Tests
```

## Flujo del chofer

### 1. Login
El chofer se loguea con RUT y contraseña. El backend valida contra la tabla `personal`.

### 2. Iniciar Jornada (3 pasos)
1. Seleccionar **Bus** (patente), **Ruta** y **Dirección** (IDA/VUELTA).
2. Verificar resumen de confirmación.
3. Iniciar jornada en el backend → activa QR + NFC.

### 3. Operación — dos modos de lectura

#### Lectura QR (pantalla dedicada)
- El chofer presiona "Leer QR del Pasajero" → abre `QrReaderScreen`.
- La **cámara frontal** está siempre activa.
- Detecta QR del pasajero con formato `BipWay|{RUT}|T{timestamp}`.
- Auto-detecta subida/bajada: verifica viaje activo del pasajero.
- **Cooldown:** 3 segundos spinner + 2 segundos resultado = 5 segundos totales.
- **Detección de duplicados:** Mismo RUT en 10 segundos se ignora.

#### Lectura NFC (siempre activa en el home)
- El lector NFC **está siempre activo** cuando hay jornada — sin necesidad de presionar botones.
- Implementado en Kotlin nativo (`MainActivity.kt`) con protocolo `IsoDep`.
- Protocolo: SELECT AID (`F0010203040506`) → READ → GET DATA → parseNdefText.
- Cuando detecta un tag, envía el texto a Flutter via `MethodChannel` (`onTagRead`).
- El home procesa el NFC automáticamente: extrae RUT → verifica viaje → registra subida o bajada.

### 4. Cambio de dirección
Botón "Cambiar Dirección" con diálogo de confirmación.

### 5. Simulación de cobro
El chofer puede crear un viaje simulado para el pasajero de prueba (`11.111.111-1`). El pasajero luego paga desde su app.

### 6. Cerrar Jornada
Cierra la jornada y muestra resumen de recaudación y viajes.

## Arquitectura del lector NFC

### Kotlin nativo (MainActivity.kt)

El lector NFC está implementado en Kotlin nativo para máxima compatibilidad:

1. Usa `NfcAdapter.enableReaderMode()` con flags `FLAG_READER_NFC_A | NFC_B | NFC_F | NFC_V`.
2. Cuando detecta un tag:
   - Intenta conexión `IsoDep` (para HCE de Android).
   - Envía SELECT AID con el AID de BipWay (`F0010203040506`).
   - Lee datos con READ BINARY y GET DATA.
   - Parsea NDEF Text Record si los datos son NDEF.
3. Envía el texto leído a Flutter via `MethodChannel("cl.luciano.validador/nfc_hce_reader")`.

### Flutter (NfcHceReaderService → NfcReaderService)

- `NfcHceReaderService`: Bridge bajo nivel al MethodChannel Kotlin.
- `NfcReaderService`: API de alto nivel con `startContinuousReading()` y stream de tags.
- `HomeChoferScreen`: Escucha el stream y procesa automáticamente cada tag.

### Flujo completo NFC

```
Pasajero (HCE)          Validador (Kotlin)         Validador (Flutter)        Backend
     │                       │                          │                      │
     │  ─── NFC tap ───►    │                          │                      │
     │                       │ IsoDep.connect()         │                      │
     │                       │ SELECT AID F00102...     │                      │
     │  ◄── SELECT OK ────  │                          │                      │
     │                       │ READ BINARY / GET DATA   │                      │
     │  ◄── BipWay|RUT ───  │                          │                      │
     │                       │ onTagRead("BipWay|RUT") │                      │
     │                       │─────────────────────────►│                      │
     │                       │                          │  GET /viaje/activo/RUT│
     │                       │                          │─────────────────────►│
     │                       │                          │  {sin viaje: subida} │
     │                       │                          │◄─────────────────────│
     │                       │                          │  POST /viaje/subida  │
     │                       │                          │  {rut_pasajero: RUT} │
     │                       │                          │─────────────────────►│
     │                       │                          │  {exito: true}       │
     │                       │                          │◄─────────────────────│
     │                       │  SnackBar: SUBIDA RUT    │                      │
     │                       │◄─────────────────────────│                      │
```

## Endpoints que consume

| Método | Ruta | Uso |
|--------|------|-----|
| POST | `/api/login` | Login del chofer |
| GET | `/api/chofer/jornada/actual` | Verificar jornada activa |
| POST | `/api/chofer/jornada/iniciar` | Iniciar jornada |
| POST | `/api/chofer/jornada/cerrar` | Cerrar jornada |
| GET | `/api/tablet/buses` | Listar buses |
| GET | `/api/rutas` | Listar rutas |
| POST | `/api/viaje/subida` | Registrar subida (envía `rut_pasajero`) |
| POST | `/api/viaje/bajada` | Registrar bajada (envía `rut_pasajero`) |
| GET | `/api/viaje/activo/<rut>` | Verificar viaje activo de un pasajero |
| POST | `/api/viaje/paso-nodo-batch` | Registrar paso-nodo |
| GET | `/api/tablet/actividad` | Verificar actividad reciente del bus |
| POST | `/api/simular/subida` | Crear viaje simulado |
| POST | `/api/simular/bajada` | Registrar bajada simulada |

## Funcionalidades clave

### Lector QR (cámara frontal)
- Pantalla dedicada `QrReaderScreen` con cámara siempre activa.
- Formato QR del pasajero: `BipWay|{RUT}|T{timestamp}`
- Formato simulación: `B{bus_id}|{ruta_id}|{I|V}|T{timestamp}|N{nodo}`
- Cooldown: 5 segundos (3s spinner + 2s resultado visual).
- Duplicados: Ignora mismo RUT en 10 segundos.

### NFC siempre activo
- El lector NFC se activa automáticamente al iniciar jornada.
- No necesita botón — el pasajero acerca su teléfono y se procesa.
- Funciona con el lector Kotlin nativo (IsoDep + AID BipWay).
- Los tags se procesan automáticamente en `HomeChoferScreen._procesarNfcAuto()`.

### Auto-detección subida/bajada
El validador llama `GET /api/viaje/activo/{rut}` para verificar:
- Sin viaje activo → **SUBIDA** (POST /viaje/subida con `rut_pasajero`)
- Con viaje activo → **BAJADA** (POST /viaje/bajada con `rut_pasajero`)

### Paso-nodo offline
Cuando no hay internet, los eventos de paso-nodo se guardan en SQLite local (`pending_paso_nodo`). Se sincronizan automáticamente cada 2 minutos o al recuperar conectividad.

### Auto-detección de dirección
El sistema puede detectar automáticamente si el bus va en dirección IDA o VUELTA basándose en la posición GPS:
- Nodo ≤ 765 → IDA
- Nodo > 765 → VUELTA

## Dispositivos testados

| Dispositivo | Rol | NFC |
|-------------|-----|-----|
| Poco F7 | Pasajero (emisor HCE) | Emite HCE con AID BipWay |
| Poco M6 | Validador (lector Kotlin nativo) | Lee HCE con IsoDep |
| Lenovo Tab One | Validador (tablet production) | TBD |
| ACR122U | Lector USB (backend) | Solo tags físicos, NO HCE |

> **Importante:** El ACR122U **NO funciona con HCE de Android**. Para NFC entre teléfonos, usar el lector Kotlin nativo del validador.

## Dependencias principales

| Paquete | Versión | Uso |
|---------|---------|-----|
| `http` | ^1.2.0 | Comunicación con backend |
| `qr_flutter` | ^4.1.0 | Generación de QR |
| `mobile_scanner` | ^7.2.0 | Lectura de QR (cámara frontal) |
| `geolocator` | ^11.0.0 | GPS |
| `sqflite` | ^2.3.0 | SQLite local |
| `permission_handler` | ^11.0.0 | Permisos de cámara y NFC |
| `connectivity_plus` | ^6.0.3 | Detección de red |
| `shared_preferences` | ^2.2.0 | Persistencia de sesión |
| `intl` | ^0.20.2 | Formateo |

## Tests

```bash
cd validador_flutter

# Análisis estático
flutter analyze

# Tests unitarios
flutter test
```

## Generar APK

```bash
cd validador_flutter
flutter build apk --release
```

## Hardware recomendado

- **Tablet:** Lenovo Tab One (8.7", 4G LTE, 64GB)
- **SO mínimo:** Android 8.0 (API 26)
- **Conectividad:** 4G LTE + GPS dedicado + NFC

## Licencia

Proyecto de tesis — Universidad del Bío-Bío, 2026.

# BipWay Validador

Aplicación tablet para choferes/conductores. **Lee** el QR del pasajero, registra subida/bajada automáticamente, gestiona jornada laboral. **Versión 1.1.0** (nombre en el celular: **BipWay Empresas**).

**Paradigma:** El pasajero emite → el validador **lee** → el backend procesa el cobro.

## Novedades 1.1.0

- Sesión de jornada: el token del chofer dura 10h — al expirar, toca iniciar sesión a la nueva jornada (cierre de fin de turno).
- Mensajes exactos de logout: "Sesión iniciada en otro dispositivo" solo si otro login reemplazó la sesión; "Tu sesión expiró" si venció.
- Toda request autenticada procesa el 401 (redirect robusto al login).

## Stack

- **Flutter 3.44+** — Framework multiplataforma
- **Dart 3.12+** — Lenguaje de programación
- **Material 3** — Sistema de diseño UI
- **SQLite (sqflite)** — Persistencia local offline
- **mobile_scanner** — Lectura de códigos QR (cámara frontal)
- **geolocator** — GPS para auto-detección de dirección
- **flutter_tts** — Voz (TTS): anuncia "Subida/Bajada marcada" y "Rechazado" al escanear

## Requisitos previos

- Flutter SDK 3.44 o superior
- Android Studio
- Tablet o teléfono Android (mínimo Android 8.0)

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

## Login

La app Validador usa el endpoint `/api/login/chofer` que solo busca en la tabla `personal`. Esto asegura que solo choferes y administradores puedan autenticarse en esta app. El backend retorna `tipo_usuario` (rol) y el frontend hace routing por rol: admin → HomeAdminScreen, chofer → HomeChoferScreen.

## Estructura del proyecto

```
validador_flutter/
├── lib/
│   ├── main.dart                    # Entry point
│   ├── config/
│   │   └── api_config.dart          # URL del backend
│   ├── screens/
│   │   ├── login_screen.dart        # Login del chofer/admin
│   │   ├── home_chofer_screen.dart  # Home: QR, jornada, stats
│   │   ├── home_admin_screen.dart   # Admin: CRUD usuarios personal, indicador jornada
│   │   ├── crear_personal_screen.dart   # Formulario crear usuario personal
│   │   ├── editar_personal_screen.dart  # Formulario editar usuario personal
│   │   ├── qr_reader_screen.dart    # ★ Lector QR del pasajero (cámara frontal)
│   │   └── perfil_chofer_screen.dart # Perfil del chofer
│   ├── services/
│   │   ├── auth_service.dart        # Login/logout, JWT, esAdmin
│   │   ├── personal_admin_service.dart # CRUD admin de personal
│   │   ├── chofer_service.dart      # Jornadas, buses, rutas, subida/bajada, simulación
│   │   ├── paso_nodo_service.dart   # Registro offline de nodos
│   │   └── local_database_service.dart # SQLite local
│   ├── models/                      # Dataclasses
│   └── data/                        # Datos auxiliares
├── android/
│   └── app/src/main/
│       ├── AndroidManifest.xml      # Permisos y configuración
│       └── kotlin/.../
│           └── MainActivity.kt      # Punto de entrada nativo
├── pubspec.yaml                     # Dependencias Flutter
└── test/                            # Tests
```

## Flujo del chofer

### 1. Login
El chofer se loguea con RUT y contraseña. El backend valida contra la tabla `personal`.

### 2. Iniciar Jornada (3 pasos)
1. Seleccionar **Bus** (patente), **Ruta** y **Dirección** (IDA/VUELTA).
2. Verificar resumen de confirmación.
3. Iniciar jornada en el backend → activa QR.

### 3. Operación — lectura QR

#### Lectura QR (pantalla dedicada)
- El chofer presiona "Leer QR del Pasajero" → abre `QrReaderScreen`.
- La **cámara frontal** está siempre activa.
- Detecta QR del pasajero con formato `BipWay|{user_id}|T{timestamp_iso8601_utc}|{firma}`.
- Verifica firma HMAC-SHA256 y timestamp UTC (5 minutos de tolerancia).
- Auto-detecta subida/bajada: verifica viaje activo del pasajero.
- **Cooldown:** 3 segundos spinner + 2 segundos resultado = 5 segundos totales.
- **Detección de duplicados:** Mismo user_id en 10 segundos se ignora.

### 4. Cambio de dirección
Botón "Cambiar Dirección" con diálogo de confirmación.

### 5. Simulación de cobro
El chofer puede crear un viaje simulado para el pasajero de prueba (`11.111.111-1`). El pasajero luego paga desde su app.

### 6. Cerrar Jornada
Cierra la jornada y muestra resumen de recaudación y viajes.

## Endpoints que consume

| Método | Ruta | Uso |
|--------|------|-----|
| POST | `/api/login/chofer` | Login del chofer/admin |
| GET | `/api/chofer/jornada/actual` | Verificar jornada activa |
| POST | `/api/chofer/jornada/iniciar` | Iniciar jornada (`direccion` opcional IDA/VUELTA) |
| POST | `/api/chofer/jornada/cerrar` | Cerrar jornada |
| POST | `/api/chofer/presencia` | Heartbeat de presencia (panel admin) |
| GET | `/api/tablet/buses` | Listar buses |
| GET | `/api/rutas` | Listar rutas |
| POST | `/api/viaje/subida` | Registrar subida (envía `user_id_pasajero`) |
| POST | `/api/viaje/bajada` | Registrar bajada (envía `user_id_pasajero`) |
| GET | `/api/viaje/activo/<user_id>` | Verificar viaje activo de un pasajero |
| POST | `/api/viaje/paso-nodo-batch` | Registrar paso-nodo |
| GET | `/api/tablet/actividad` | Verificar actividad reciente del bus |
| POST | `/api/simular/subida` | Crear viaje simulado |
| POST | `/api/simular/bajada` | Registrar bajada simulada |

## Funcionalidades clave

### Lector QR (cámara frontal)
- Pantalla dedicada `QrReaderScreen` con cámara siempre activa.
- Formato QR del pasajero: `BipWay|{user_id}|T{timestamp_iso8601_utc}|{firma}`
- Formato simulación: `B{bus_id}|{ruta_id}|{I|V}|T{timestamp}|N{nodo}`
- Verificación HMAC-SHA256 + timestamp UTC (5 min tolerancia).
- Cooldown: 5 segundos (3s spinner + 2s resultado visual).
- Duplicados: Ignora mismo user_id en 10 segundos.
- **FLAG_SECURE** bloquea grabación de pantalla.

### Auto-detección subida/bajada
El validador llama `GET /api/viaje/activo/{user_id}` para verificar:
- Sin viaje activo → **SUBIDA** (POST /viaje/subida con `user_id_pasajero`)
- Con viaje activo → **BAJADA** (POST /viaje/bajada con `user_id_pasajero`)
- El backend resuelve `user_id` → RUT internamente, nunca exponiendo el RUT

### Verificación offline de baneados
Al iniciar jornada, el validador descarga la lista de IDs de usuarios baneados (3+ deudas). Si un usuario baneado intenta hacer check-in, se rechaza inmediatamente sin necesidad de conexión a internet.

### Formateo automático de RUT
Los campos de RUT aceptan solo números y K/k. El sistema formatea automáticamente: `11111111` → `11.111.111-1`.

### Paso-nodo offline
Cuando no hay internet, los eventos de paso-nodo se guardan en SQLite local (`pending_paso_nodo`). Se sincronizan automáticamente cada 2 minutos o al recuperar conectividad.

### Auto-detección de dirección
El sistema puede detectar automáticamente si el bus va en dirección IDA o VUELTA basándose en la posición GPS (PUNTO_MEDIO_RUTA = 90, ~180 nodos):
- Nodo ≤ 90 → IDA
- Nodo > 90 → VUELTA

## Nota sobre NFC

El código de lectura NFC (Kotlin nativo y servicios asociados) se desarrolló como **trabajo experimental** durante la tesis. **No forma parte de la versión final 1.1.0**: el flujo operativo oficial del validador es la lectura QR con la cámara frontal. Se conserva en el repositorio únicamente como registro de la investigación.

## Dispositivos testados

| Dispositivo | Rol |
|-------------|-----|
| Poco F7 | Pasajero |
| Poco M6 | Validador (pruebas) |
| Redmi 9C | Validador (pruebas) |
| Lenovo Tab One | Validador (tablet de producción) |

## Dependencias principales

| Paquete | Versión | Uso |
|---------|---------|-----|
| `http` | ^1.2.0 | Comunicación con backend |
| `mobile_scanner` | ^7.4.1 | Lectura de QR (cámara frontal) |
| `geolocator` | ^11.0.0 | GPS |
| `sqflite` | ^2.3.0 | SQLite local |
| `permission_handler` | ^11.0.0 | Permisos de cámara |
| `connectivity_plus` | ^6.0.3 | Detección de red |
| `shared_preferences` | ^2.2.0 | Persistencia de sesión |
| `intl` | ^0.20.2 | Formateo |
| `flutter_tts` | ^4.2.5 | Voz (TTS) de feedback al escanear |

## Tests

```bash
cd validador_flutter

# Análisis estático
flutter analyze

# Todos los tests (61 tests)
flutter test

# Solo tests de tarifas (29 tests - evidencia de tesis)
flutter test test/fare_calculator_test.dart

# Solo tests de viajes offline / anti-fraude (26 tests)
flutter test test/local_trip_manager_test.dart
```

### Pruebas de evidencia de tesis

`test/fare_calculator_test.dart` (29 tests) + `local_trip_manager_test.dart` (26 tests):

- Tarifa por tramos con mínima (defaults 58.18 / 7.27 / umbral 10)
- `calcularDiferenciado()` y `calcularPorDistancia()`
- Anti-fraude local (dirección + progresión de nodos, `direccionCheckIn`)
- Deuda por saldo insuficiente (saldo negativo)
- Auto-cierre en terminal
- Batch JSON para sync offline

**Resultado 2026-10-22: 61/61 PASS.**

## Generar APK

```bash
cd validador_flutter
flutter build apk --release
```

## Hardware recomendado

- **Tablet:** Lenovo Tab One (8.7", 4G LTE, 64GB)
- **SO mínimo:** Android 8.0 (API 26)
- **Conectividad:** 4G LTE + GPS dedicado

## Licencia

Proyecto de tesis — Universidad del Bío-Bío, 2026.

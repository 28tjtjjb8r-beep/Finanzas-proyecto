# Finanzas – app de finanzas personales (SwiftUI + SwiftData)

Requiere iOS 17 o superior. Todos los datos se guardan localmente en el iPhone.

## Cómo generar el .ipa sin Mac

1. Crea un repositorio en GitHub (si es **público**, los minutos de compilación en macOS son ilimitados).
2. Sube TODO el contenido de esta carpeta, incluida la carpeta oculta `.github`.
   - Si no logras subir `.github`, en GitHub usa "Add file → Create new file", escribe como nombre
     `.github/workflows/build.yml` y pega el contenido del archivo `build.yml`.
3. Ve a la pestaña **Actions**. La compilación arranca sola al subir los archivos (o ejecútala con "Run workflow").
4. Cuando termine (unos 5-10 min), entra a la ejecución y descarga el artefacto **Finanzas-ipa** (viene en un .zip con `Finanzas.ipa` dentro).
5. Pasa el `.ipa` al iPhone y ábrelo desde LiveContainer.

Si la compilación falla, abre el paso que salió en rojo, copia el error y pégaselo a Claude.

## Qué incluye la versión 1

- Cuentas con dos ajustes independientes: "Mostrar en la lista" e "Incluir en el saldo total".
- Transferencias entre cuentas (no cuentan como gasto ni ingreso).
- Resumen con saldo total, ahorros aparte y gráfica de gastos por categoría.
- Presupuestos mensuales por categoría.
- Movimientos recurrentes.
- Categorías editables.
- Respaldo/restauración en JSON y exportación a CSV.

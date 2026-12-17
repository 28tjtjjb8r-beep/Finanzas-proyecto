# Finanzas – app de finanzas personales (SwiftUI + SwiftData)

Requiere iOS 17 o superior. Todos los datos se guardan localmente en el iPhone.

## Cómo generar el .ipa sin Mac

1. Sube TODO el contenido de esta carpeta a tu repositorio de GitHub (los archivos con el mismo nombre se
   reemplazan; incluye la carpeta `Finanzas` completa y `.github`).
2. En la pestaña **Actions** la compilación arranca sola (o usa "Run workflow").
3. Descarga el artefacto **Finanzas-ipa**, descomprime y abre `Finanzas.ipa` en LiveContainer.

Si la compilación falla, copia el error del paso en rojo y pásaselo a Claude.

## Qué incluye

- Pantallas con cabecera de color, hoja redondeada y barra inferior flotante con "+".
- Formulario de gasto / ingreso / transferencia: Realizado, fecha, descripción con sugerencias,
  categoría › subcategoría, cuenta, adjunto (foto o archivo), Repetido (cantidad y período),
  observaciones, etiquetas, ignorar, y calculadora en el monto.
- Pendientes (pin rojo) en la lista y tarjeta "Pendientes" en Principal.
- Cuentas con "Mostrar en la lista" e "Incluir en el saldo total" independientes.
- Presupuestos, categorías con subcategorías, series repetidas.
- Importar CSV / Excel (.xlsx) y exportar CSV con las mismas columnas que el informe de Mobills.
- Respaldo/restauración JSON (incluye adjuntos).

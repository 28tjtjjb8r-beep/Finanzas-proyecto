# Finanzas – app de finanzas personales (SwiftUI + SwiftData)

Requiere iOS 17 o superior. Todos los datos se guardan localmente en el iPhone.

## Cómo generar el .ipa sin Mac

1. Sube TODO el contenido de esta carpeta a tu repositorio de GitHub (si ya lo tienes, los archivos con el
   mismo nombre se reemplazan; incluye la carpeta `Finanzas` completa y `.github`).
2. En la pestaña **Actions** la compilación arranca sola (o usa "Run workflow").
3. Descarga el artefacto **Finanzas-ipa**, descomprime y abre `Finanzas.ipa` en LiveContainer.

Si la compilación falla, copia el error del paso en rojo y pásaselo a Claude.

## Qué incluye

- Diseño con cabecera de color y hoja redondeada, barra inferior flotante con botón "+".
- Pantalla "Transacciones": navegación por mes, saldo actual y balance mensual, búsqueda,
  agrupado por día, filtros por tipo y por cuenta.
- Formulario de gasto / ingreso / transferencia en pantalla completa (se colorea según el tipo).
- Cuentas con "Mostrar en la lista" e "Incluir en el saldo total" independientes.
- Presupuestos por categoría y mes, recurrentes, categorías editables.
- **Importar CSV / Excel (.xlsx)** en Más → Datos y ajustes (formato Mobills:
  Fecha, Descripción, Valor, Cuenta, Categoria, Subcategoria, Tags).
- Respaldo/restauración JSON y exportación CSV.

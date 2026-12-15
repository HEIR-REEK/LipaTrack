import 'package:sqflite/sqflite.dart';

import '../local_data_exception.dart';
import 'storage_values.dart';

const _unitScale = 1000000;
const inventorySchema = <String>[
  '''CREATE TABLE units (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL COLLATE NOCASE UNIQUE,
    symbol TEXT NOT NULL,
    category TEXT NOT NULL,
    base_unit_id INTEGER NOT NULL REFERENCES units(id),
    factor_micros INTEGER NOT NULL CHECK(factor_micros BETWEEN 1 AND $maxStoredUnits),
    allow_fraction INTEGER NOT NULL CHECK(allow_fraction IN (0, 1))
  )''',
  '''INSERT INTO units(id, name, symbol, category, base_unit_id, factor_micros, allow_fraction) VALUES
    (1, 'kg', 'kg', 'Mass', 1, 1000000, 1),
    (2, 'g', 'g', 'Mass', 1, 1000, 1),
    (3, 'L', 'L', 'Volume', 3, 1000000, 1),
    (4, 'ml', 'ml', 'Volume', 3, 1000, 1),
    (5, 'm', 'm', 'Length', 5, 1000000, 1),
    (6, 'cm', 'cm', 'Length', 5, 10000, 1),
    (7, 'mm', 'mm', 'Length', 5, 1000, 1),
    (8, 'piece', 'piece', 'Count', 8, 1000000, 0),
    (9, 'packet', 'packet', 'Count', 9, 1000000, 0),
    (10, 'bottle', 'bottle', 'Count', 10, 1000000, 0),
    (11, 'box', 'box', 'Count', 11, 1000000, 0),
    (12, 'carton', 'carton', 'Count', 12, 1000000, 0)''',
  '''CREATE TABLE products (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL,
    category TEXT NOT NULL,
    code TEXT COLLATE NOCASE UNIQUE,
    description TEXT NOT NULL DEFAULT '',
    unit_id INTEGER NOT NULL REFERENCES units(id),
    cost_cents INTEGER NOT NULL CHECK(cost_cents BETWEEN 0 AND $maxStoredUnits),
    price_cents INTEGER NOT NULL CHECK(price_cents BETWEEN 1 AND $maxStoredUnits),
    stock_micros INTEGER NOT NULL CHECK(stock_micros BETWEEN 0 AND $maxStoredUnits),
    threshold_micros INTEGER NOT NULL CHECK(threshold_micros BETWEEN 0 AND $maxStoredUnits)
  )''',
  '''CREATE TABLE stock_movements (
    id INTEGER PRIMARY KEY,
    product_id INTEGER NOT NULL REFERENCES products(id),
    quantity_micros INTEGER NOT NULL CHECK(quantity_micros != 0),
    kind TEXT NOT NULL CHECK(kind IN ('OPENING', 'RECEIPT', 'ADJUSTMENT', 'SALE')),
    reason TEXT NOT NULL,
    cost_cents INTEGER,
    created_at TEXT NOT NULL
  )''',
  '''CREATE TABLE price_history (
    id INTEGER PRIMARY KEY,
    product_id INTEGER NOT NULL REFERENCES products(id),
    price_cents INTEGER NOT NULL,
    created_at TEXT NOT NULL
  )''',
];

class InventoryStore {
  InventoryStore(this._db, this._now);

  final Database _db;
  final DateTime Function() _now;

  Future<Row> read() => _db.transaction((txn) async {
        final products = await txn.rawQuery('''
          SELECT p.*, u.name AS unit FROM products p JOIN units u ON u.id = p.unit_id
          ORDER BY p.name COLLATE NOCASE, p.id
        ''');
        final units = await txn.rawQuery('''
          SELECT u.*, b.name AS base FROM units u JOIN units b ON b.id = u.base_unit_id
          ORDER BY u.name COLLATE NOCASE
        ''');
        return {
          'products': [
            for (final row in products)
              {
                ...row,
                'price': moneyText(row['price_cents'] as int),
                'cost': moneyText(row['cost_cents'] as int),
                'threshold': qtyText(row['threshold_micros'] as int),
                'quantity': qtyText(row['stock_micros'] as int),
                'low': (row['stock_micros'] as int) <=
                    (row['threshold_micros'] as int),
              },
          ],
          'units': [
            for (final row in units)
              {
                ...row,
                'decimals': row['allow_fraction'] == 1,
                'factor': qtyText(row['factor_micros'] as int)
              },
          ],
        };
      });

  Future<int> createProduct(
          {required Row details,
          required String unit,
          required String quantity}) =>
      _unique(
          'That product code is already in use.',
          () => _db.transaction((txn) async {
                final selected = await _unit(txn, name: unit);
                final fields = _details(details, selected);
                final opening = _quantity(quantity, selected, 'opening stock');
                if (opening < 0) {
                  throw const LocalDataException(
                      'Opening stock cannot be negative.');
                }
                final id = await txn.insert('products', {
                  ...fields,
                  'unit_id': selected['id'],
                  'stock_micros': opening
                });
                if (opening > 0) await _record(txn, id, opening, 'OPENING');
                await _price(txn, id, fields['price_cents']);
                return id;
              }));

  Future<void> updateProduct(Object? id, Row details) => _unique(
      'That product code is already in use.',
      () => _db.transaction((txn) async {
            final productId = localId(id, 'product');
            final product = await _product(txn, productId);
            final unit = await _unit(txn, id: product['unit_id'] as int);
            final fields = _details(details, unit);
            await txn.update('products', fields,
                where: 'id = ?', whereArgs: [productId]);
            if (fields['price_cents'] != product['price_cents']) {
              await _price(txn, productId, fields['price_cents']);
            }
          }));

  Future<int> createUnit(
          {required String name,
          required String base,
          required String factor,
          required bool decimals}) =>
      _unique(
          'That unit name is already in use.',
          () => _db.transaction((txn) async {
                final text =
                    cleanText(name, field: 'a unit name', maxLength: 160);
                final value = microUnits(factor, field: 'conversion factor');
                if (value <= 0) {
                  throw const LocalDataException(
                      'The conversion factor must be positive.');
                }
                final unit = await _unit(txn, name: base);
                if (unit['id'] != unit['base_unit_id']) {
                  throw const LocalDataException('Choose a base unit.');
                }
                return txn.insert('units', {
                  'name': text,
                  'symbol': text,
                  'category': unit['category'],
                  'base_unit_id': unit['id'],
                  'factor_micros': value,
                  'allow_fraction': decimals ? 1 : 0,
                });
              }));

  Future<void> changeStock(
          {required Object? productId,
          required String quantity,
          String? unit,
          String reason = '',
          required bool receipt}) =>
      _db.transaction((txn) async {
        final id = localId(productId, 'product');
        final product = await _product(txn, id);
        final target = await _unit(txn, id: product['unit_id'] as int);
        final source = unit == null ? target : await _unit(txn, name: unit);
        final delta = _converted(quantity, source, target);
        if (receipt ? delta <= 0 : delta == 0) {
          throw LocalDataException(receipt
              ? 'Enter a positive quantity.'
              : 'Quantity cannot be zero.');
        }
        final note = cleanText(reason,
            field: 'an adjustment reason',
            maxLength: 300,
            requiredValue: !receipt);
        await _change(txn, product, delta, receipt ? 'RECEIPT' : 'ADJUSTMENT',
            reason: note);
      });

  /// Deducts inventory and snapshots a sale line inside checkout's transaction.
  Future<Row> takeForSale(Transaction txn,
      {required int productId,
      required int unitId,
      required Object? quantity,
      required Object? expectedPrice}) async {
    final product = await _product(txn, productId);
    final price = product['price_cents'] as int;
    if (expectedPrice != null &&
        minorUnits(expectedPrice, field: 'expected price') != price) {
      throw LocalDataException(
          'The price of ${product['name']} changed. Refresh your cart and try again.');
    }
    final source = await _unit(txn, id: unitId);
    final target = await _unit(txn, id: product['unit_id'] as int);
    final stockQuantity = _converted(quantity, source, target);
    if (stockQuantity <= 0) {
      throw const LocalDataException('Enter a positive quantity.');
    }
    // Half-up from exact scaled integer stock quantity times price per unit.
    final lineCents = (BigInt.from(stockQuantity) * BigInt.from(price) +
            BigInt.from(_unitScale ~/ 2)) ~/
        BigInt.from(_unitScale);
    if (lineCents > BigInt.from(maxStoredUnits)) {
      throw const LocalDataException('The sale line amount is too large.');
    }
    await _change(txn, product, -stockQuantity, 'SALE');
    return {
      'product_id': productId,
      'name': product['name'],
      'unit': source['name'],
      'quantity': qtyText(_quantity(quantity, source, 'quantity')),
      'stock_unit': target['name'],
      'stock_quantity': qtyText(stockQuantity),
      'unit_price': moneyText(price),
      'line_total': moneyText(lineCents.toInt()),
      'line_total_cents': lineCents.toInt(),
    };
  }

  Future<void> _change(Transaction txn, Row product, int delta, String kind,
      {String reason = ''}) async {
    final id = product['id'] as int;
    final next = (product['stock_micros'] as int) + delta;
    if (next < 0) {
      throw LocalDataException('Not enough stock for ${product['name']}.');
    }
    if (next > maxStoredUnits) {
      throw const LocalDataException('The new stock quantity is too large.');
    }
    await txn.update('products', {'stock_micros': next},
        where: 'id = ?', whereArgs: [id]);
    await _record(txn, id, delta, kind,
        reason: reason,
        cost: kind == 'RECEIPT' ? product['cost_cents'] as int : null);
  }

  Future<Row> _product(DatabaseExecutor db, int id) async {
    final rows = await db.query('products', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) throw const LocalDataException('Product not found.');
    return rows.single;
  }

  Future<Row> _unit(DatabaseExecutor db, {int? id, String? name}) async {
    final rows = await db.query('units',
        where: id == null ? 'name = ?' : 'id = ?',
        whereArgs: [id ?? name?.trim()]);
    if (rows.isEmpty) throw const LocalDataException('Unit not found.');
    return rows.single;
  }

  Row _details(Row input, Row unit) {
    final code = cleanText(input['code'],
        field: 'product code', maxLength: 100, requiredValue: false);
    final price = minorUnits(input['price'], field: 'selling price');
    final cost = minorUnits(input['cost'], field: 'cost');
    final threshold =
        _quantity(input['threshold'], unit, 'low-stock threshold');
    if (price <= 0 || cost < 0 || threshold < 0) {
      throw const LocalDataException(
          'Enter a positive price and nonnegative cost and threshold.');
    }
    return {
      'name': cleanText(input['name'], field: 'a product name', maxLength: 160),
      'category':
          cleanText(input['category'], field: 'a category', maxLength: 160),
      'description': cleanText(input['description'],
          field: 'description', maxLength: 1000, requiredValue: false),
      'code': code.isEmpty ? null : code,
      'price_cents': price,
      'cost_cents': cost,
      'threshold_micros': threshold,
    };
  }

  int _quantity(Object? value, Row unit, String field) {
    final scaled = microUnits(value, field: field);
    _requireWhole(scaled, unit);
    return scaled;
  }

  void _requireWhole(int micros, Row unit) {
    if (unit['allow_fraction'] == 0 && micros % _unitScale != 0) {
      throw LocalDataException('Use whole numbers for ${unit['name']}.');
    }
  }

  int _converted(Object? value, Row source, Row target) {
    if (source['base_unit_id'] != target['base_unit_id']) {
      throw const LocalDataException('These units are incompatible.');
    }
    final sourceQuantity = _quantity(value, source, 'quantity');
    final product = BigInt.from(sourceQuantity) *
        BigInt.from(source['factor_micros'] as int);
    final divisor = BigInt.from(target['factor_micros'] as int);
    if (product.remainder(divisor) != BigInt.zero) {
      throw const LocalDataException(
          'The conversion needs more than six decimal places in the stock unit.');
    }
    final result = product ~/ divisor;
    if (result.abs() > BigInt.from(maxStoredUnits)) {
      throw const LocalDataException('The converted quantity is too large.');
    }
    final micros = result.toInt();
    _requireWhole(micros, target);
    return micros;
  }

  Future<int> _record(Transaction txn, int id, int quantity, String kind,
          {String reason = '', int? cost}) =>
      txn.insert('stock_movements', {
        'product_id': id,
        'quantity_micros': quantity,
        'kind': kind,
        'reason': reason,
        'cost_cents': cost,
        'created_at': timestamp(_now()),
      });

  Future<int> _price(Transaction txn, int id, Object? price) =>
      txn.insert('price_history', {
        'product_id': id,
        'price_cents': price,
        'created_at': timestamp(_now()),
      });
}

Future<T> _unique<T>(String message, Future<T> Function() write) async {
  try {
    return await write();
  } on DatabaseException catch (error) {
    if (error.isUniqueConstraintError()) throw LocalDataException(message);
    rethrow;
  }
}

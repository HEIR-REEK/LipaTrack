from .models import Unit

STANDARD = {
    "g": ("kg", "0.001"),
    "ml": ("L", "0.001"),
    "mm": ("m", "0.001"),
    "cm": ("m", "0.01"),
}
for name in ("kg", "L", "m", "piece", "packet", "bottle", "box", "carton"):
    STANDARD[name] = (name, "1")


def seed_units(db, business_id):
    for name, (base, factor) in STANDARD.items():
        db.add(
            Unit(
                business_id=business_id,
                name=name,
                base=base,
                factor=factor,
                decimals=base in ("kg", "L", "m"),
            )
        )

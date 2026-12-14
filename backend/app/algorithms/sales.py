from decimal import Decimal, ROUND_HALF_UP, localcontext
from fastapi import HTTPException
from ..inventory import validate
from ..models import Unit


def calculate(
    quantity: Decimal, source: Unit, target: Unit, price: Decimal
) -> tuple[Decimal, Decimal]:
    """Return exact inventory quantity and KSh rounded once per receipt line."""
    if source.base != target.base:
        raise HTTPException(422, "Incompatible sale unit")
    validate(quantity, source)
    with localcontext() as ctx:
        ctx.prec = 60
        converted = quantity * source.factor / target.factor
        validate(converted, target)
        amount = (converted * price).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
        if amount <= 0:
            raise HTTPException(422, "Line amount must be at least KSh 0.01")
        return converted, amount

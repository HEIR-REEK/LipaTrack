from .lending import router as lending
from .debts import router as debts
from .sales import router as sales
from .inventory import router as inventory
from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse

from .accounts import router

app = FastAPI()
app.include_router(router)
app.include_router(inventory)
app.include_router(sales)
app.include_router(debts)
app.include_router(lending)


@app.exception_handler(RequestValidationError)
async def invalid(request: Request, exc: RequestValidationError):
    # Avoid reflecting submitted passwords or other sensitive values.
    return JSONResponse(
        status_code=422, content={"detail": "Check your details and try again."}
    )

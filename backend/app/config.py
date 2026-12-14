import os

from dotenv import load_dotenv

load_dotenv()
secret = os.environ["JWT_SECRET"]
if len(secret) < 32:
    raise RuntimeError("Set a strong JWT_SECRET")

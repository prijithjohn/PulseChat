from sqlalchemy import text

from app.db.session import engine

email = "pulsechat.test@example.com"

try:
    with engine.connect() as connection:
        identity = connection.execute(
            text("SELECT DB_NAME(), @@SERVERNAME")
        ).one()

        exists = connection.execute(
            text(
                "SELECT CASE WHEN EXISTS "
                "(SELECT 1 FROM dbo.users WHERE email = :email) "
                "THEN 1 ELSE 0 END"
            ),
            {"email": email},
        ).scalar_one()

    print("DATABASE CONNECTION: PASS", flush=True)
    print(f"DATABASE NAME: {identity[0]}", flush=True)
    print(f"SERVER IDENTITY: {identity[1]}", flush=True)
    print(f"EMAIL CHECK: {'EXISTS' if exists else 'NOT FOUND'}", flush=True)
    print("WRITES PERFORMED: NONE", flush=True)

except Exception as exc:
    print("DATABASE CONNECTION: FAIL", flush=True)
    print(f"ERROR TYPE: {type(exc).__name__}", flush=True)
    raise

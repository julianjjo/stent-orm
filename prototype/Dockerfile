FROM ubuntu:24.04
RUN apt-get update && apt-get install -y --no-install-recommends \
    llvm-18 clang-18 libclang-rt-18-dev libc6-dev binutils sqlite3 libsqlite3-dev mysql-client libmysqlclient-dev \
    postgresql-client libpq-dev \
    && rm -rf /var/lib/apt/lists/*
# Blood has no releases: use the compiler binary it commits, pinned by commit and hash.
ADD --checksum=sha256:ad7067b6cb3024abcdb5f7c6b1dd121839690b82f2645e1a1051a260145ca822 --chmod=755 \
    https://raw.githubusercontent.com/jkindrix/blood/3ceccbd2d0a57d43bf6d45a197fdc90d553eddf2/bootstrap/seed /opt/blood/blood
ADD --checksum=sha256:b46bfbc68f268cec4dd4fd26ea4fe9772cf435adc4cfe4d52c75d0a9ffe91ae0 \
    https://raw.githubusercontent.com/jkindrix/blood/3ceccbd2d0a57d43bf6d45a197fdc90d553eddf2/bootstrap/libblood_runtime_blood.a /opt/blood/runtime.a
# Blood cannot declare libraries to link. It does link whatever file this variable
# names, so point it at an ld script that adds the database clients to the runtime.
RUN echo 'INPUT(/opt/blood/runtime.a -lsqlite3 -lmysqlclient -lpq)' > /opt/blood/runtime-db.a
ENV BLOOD_RUST_RUNTIME=/opt/blood/runtime-db.a
WORKDIR /app
COPY *.blood *.c *.sh ./
CMD ["bash", "check.sh"]

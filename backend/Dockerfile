# Build a self-contained native executable, ship it on an empty base image.
FROM dart:stable AS build
WORKDIR /app
COPY pubspec.* ./
RUN dart pub get
COPY . .
RUN dart pub get --offline && dart compile exe bin/server.dart -o bin/server

FROM scratch
COPY --from=build /runtime/ /
COPY --from=build /app/bin/server /app/bin/server
# Mount a volume for the audit log, e.g. -v audit:/data
ENV AUDIT_LOG_FILE=/data/audit.jsonl
USER 65534:65534
EXPOSE 8080
CMD ["/app/bin/server"]

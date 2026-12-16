# Etapa 1: compila el servidor a un ejecutable nativo con el SDK de Dart.
FROM dart:stable AS build
WORKDIR /app
COPY pubspec.* ./
RUN dart pub get
COPY . .
RUN dart pub get --offline && dart compile exe bin/server.dart -o bin/server

# Etapa 2: imagen mínima con solo el ejecutable y las librerías que necesita
# (la imagen final no lleva el SDK: ocupa unos pocos MB).
FROM scratch
COPY --from=build /runtime/ /
COPY --from=build /app/bin/server /app/bin/server
# Cloud Run pone la variable PORT; en local se usa 8080.
EXPOSE 8080
CMD ["/app/bin/server"]

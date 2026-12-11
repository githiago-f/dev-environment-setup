# registrar: your computers sign in here so AdGuard answers their DNS (see main.go)
FROM golang:1.26-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go test ./... && CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /registrar .

FROM alpine:3
RUN apk add --no-cache ca-certificates
COPY --from=build /registrar /usr/local/bin/registrar
ENTRYPOINT ["registrar"]

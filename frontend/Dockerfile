FROM --platform=$BUILDPLATFORM node:18.17.0-bookworm-slim AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN CYPRESS_INSTALL_BINARY=0 npm ci --no-audit --no-fund
COPY public/ public/
COPY src/ src/
COPY tsconfig.json .
ENV REACT_APP_BACKEND_URL=/api
RUN npm run build

FROM nginx:1.30-alpine
ENV BACKEND_HOST=backend
COPY default.conf /etc/nginx/templates/default.conf.template
COPY --from=build /app/build/ /usr/share/nginx/html/

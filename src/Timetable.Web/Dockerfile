# Вебзастосунок CollegeTimetable (ASP.NET Core MVC, .NET 10).
# Контекст збирання — каталог src/ (див. docker-compose.yml і src/.dockerignore):
#   docker compose up -d --build
# Секрети в образ не потрапляють: appsettings.local.json виключено, рядок підключення
# і пароль демо-входу передаються змінними середовища з .env.

FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
# Спершу лише файли проєктів — шар із відновленими пакетами кешується між збираннями
COPY Timetable.Domain/Timetable.Domain.csproj Timetable.Domain/
COPY Timetable.Data/Timetable.Data.csproj Timetable.Data/
COPY Timetable.Web/Timetable.Web.csproj Timetable.Web/
RUN dotnet restore Timetable.Web/Timetable.Web.csproj
COPY Timetable.Domain/ Timetable.Domain/
COPY Timetable.Data/ Timetable.Data/
COPY Timetable.Web/ Timetable.Web/
RUN dotnet publish Timetable.Web/Timetable.Web.csproj -c Release -o /app --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
ENV ASPNETCORE_HTTP_PORTS=8080 \
    TZ=Europe/Kyiv
# Ключі Data Protection (cookie входу) — у томі, щоб сеанси переживали перезапуск контейнера
RUN mkdir -p /home/app/.aspnet/DataProtection-Keys && chown -R app:app /home/app/.aspnet
COPY --from=build /app .
USER app
EXPOSE 8080
ENTRYPOINT ["dotnet", "Timetable.Web.dll"]

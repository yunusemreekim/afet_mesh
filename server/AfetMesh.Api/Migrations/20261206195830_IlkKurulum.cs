using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

#pragma warning disable CA1814 // Prefer jagged arrays over multidimensional

namespace AfetMesh.Api.Migrations
{
    /// <inheritdoc />
    public partial class IlkKurulum : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "Kullanicilar",
                columns: table => new
                {
                    Id = table.Column<string>(type: "nvarchar(64)", maxLength: 64, nullable: false),
                    Ad = table.Column<string>(type: "nvarchar(50)", maxLength: 50, nullable: false),
                    IlkKayit = table.Column<DateTimeOffset>(type: "datetimeoffset", nullable: false),
                    SonGorulme = table.Column<DateTimeOffset>(type: "datetimeoffset", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_Kullanicilar", x => x.Id);
                });

            migrationBuilder.CreateTable(
                name: "Mesajlar",
                columns: table => new
                {
                    Id = table.Column<string>(type: "nvarchar(64)", maxLength: 64, nullable: false),
                    OlayId = table.Column<string>(type: "nvarchar(64)", maxLength: 64, nullable: true),
                    Tip = table.Column<string>(type: "nvarchar(16)", maxLength: 16, nullable: false),
                    GonderenId = table.Column<string>(type: "nvarchar(64)", maxLength: 64, nullable: false),
                    GonderenAd = table.Column<string>(type: "nvarchar(50)", maxLength: 50, nullable: false),
                    Icerik = table.Column<string>(type: "nvarchar(1000)", maxLength: 1000, nullable: false),
                    Enlem = table.Column<double>(type: "float", nullable: true),
                    Boylam = table.Column<double>(type: "float", nullable: true),
                    Pil = table.Column<int>(type: "int", nullable: true),
                    Zaman = table.Column<DateTimeOffset>(type: "datetimeoffset", nullable: false),
                    Ttl = table.Column<int>(type: "int", nullable: false),
                    Adim = table.Column<int>(type: "int", nullable: false),
                    SunucuyaGelis = table.Column<DateTimeOffset>(type: "datetimeoffset", nullable: false),
                    IletenCihazId = table.Column<string>(type: "nvarchar(64)", maxLength: 64, nullable: true),
                    Durum = table.Column<string>(type: "nvarchar(16)", maxLength: 16, nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_Mesajlar", x => x.Id);
                });

            migrationBuilder.CreateTable(
                name: "ToplanmaAlanlari",
                columns: table => new
                {
                    Id = table.Column<int>(type: "int", nullable: false)
                        .Annotation("SqlServer:Identity", "1, 1"),
                    Ad = table.Column<string>(type: "nvarchar(100)", maxLength: 100, nullable: false),
                    Enlem = table.Column<double>(type: "float", nullable: false),
                    Boylam = table.Column<double>(type: "float", nullable: false),
                    Aciklama = table.Column<string>(type: "nvarchar(250)", maxLength: 250, nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_ToplanmaAlanlari", x => x.Id);
                });

            migrationBuilder.InsertData(
                table: "ToplanmaAlanlari",
                columns: new[] { "Id", "Aciklama", "Ad", "Boylam", "Enlem" },
                values: new object[,]
                {
                    { 1, "Fatih", "Yenikapı Etkinlik Alanı (örnek)", 28.956, 41.000999999999998 },
                    { 2, "Şişli / Beşiktaş", "Maçka Demokrasi Parkı (örnek)", 28.992999999999999, 41.043999999999997 },
                    { 3, "Kadıköy", "Yoğurtçu Parkı (örnek)", 29.033000000000001, 40.984499999999997 },
                    { 4, "Üsküdar", "Fethi Paşa Korusu (örnek)", 29.023, 41.033999999999999 },
                    { 5, "Bakırköy", "Bakırköy Botanik Parkı (örnek)", 28.859000000000002, 40.975999999999999 }
                });

            migrationBuilder.CreateIndex(
                name: "IX_Mesajlar_OlayId",
                table: "Mesajlar",
                column: "OlayId");

            migrationBuilder.CreateIndex(
                name: "IX_Mesajlar_Tip",
                table: "Mesajlar",
                column: "Tip");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "Kullanicilar");

            migrationBuilder.DropTable(
                name: "Mesajlar");

            migrationBuilder.DropTable(
                name: "ToplanmaAlanlari");
        }
    }
}

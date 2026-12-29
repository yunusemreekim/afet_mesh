using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace AfetMesh.Api.Migrations
{
    /// <inheritdoc />
    public partial class PanelGirisBanTakip : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<DateTimeOffset>(
                name: "DurumZamani",
                table: "Mesajlar",
                type: "datetimeoffset",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "BanNedeni",
                table: "Kullanicilar",
                type: "nvarchar(250)",
                maxLength: 250,
                nullable: true);

            migrationBuilder.AddColumn<DateTimeOffset>(
                name: "BanZamani",
                table: "Kullanicilar",
                type: "datetimeoffset",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "BanlayanId",
                table: "Kullanicilar",
                type: "int",
                nullable: true);

            migrationBuilder.AddColumn<bool>(
                name: "Banli",
                table: "Kullanicilar",
                type: "bit",
                nullable: false,
                defaultValue: false);

            migrationBuilder.CreateTable(
                name: "PanelKullanicilari",
                columns: table => new
                {
                    Id = table.Column<int>(type: "int", nullable: false)
                        .Annotation("SqlServer:Identity", "1, 1"),
                    KullaniciAdi = table.Column<string>(type: "nvarchar(50)", maxLength: 50, nullable: false),
                    SifreHash = table.Column<string>(type: "nvarchar(256)", maxLength: 256, nullable: false),
                    Rol = table.Column<string>(type: "nvarchar(16)", maxLength: 16, nullable: false),
                    Olusturma = table.Column<DateTimeOffset>(type: "datetimeoffset", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_PanelKullanicilari", x => x.Id);
                });

            migrationBuilder.CreateTable(
                name: "Takipler",
                columns: table => new
                {
                    GonderenId = table.Column<string>(type: "nvarchar(64)", maxLength: 64, nullable: false),
                    PanelKullaniciId = table.Column<int>(type: "int", nullable: false),
                    Baslangic = table.Column<DateTimeOffset>(type: "datetimeoffset", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_Takipler", x => x.GonderenId);
                    table.ForeignKey(
                        name: "FK_Takipler_PanelKullanicilari_PanelKullaniciId",
                        column: x => x.PanelKullaniciId,
                        principalTable: "PanelKullanicilari",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_Mesajlar_GonderenId",
                table: "Mesajlar",
                column: "GonderenId");

            migrationBuilder.CreateIndex(
                name: "IX_Kullanicilar_BanlayanId",
                table: "Kullanicilar",
                column: "BanlayanId");

            migrationBuilder.CreateIndex(
                name: "IX_PanelKullanicilari_KullaniciAdi",
                table: "PanelKullanicilari",
                column: "KullaniciAdi",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_Takipler_PanelKullaniciId",
                table: "Takipler",
                column: "PanelKullaniciId");

            migrationBuilder.AddForeignKey(
                name: "FK_Kullanicilar_PanelKullanicilari_BanlayanId",
                table: "Kullanicilar",
                column: "BanlayanId",
                principalTable: "PanelKullanicilari",
                principalColumn: "Id",
                onDelete: ReferentialAction.SetNull);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropForeignKey(
                name: "FK_Kullanicilar_PanelKullanicilari_BanlayanId",
                table: "Kullanicilar");

            migrationBuilder.DropTable(
                name: "Takipler");

            migrationBuilder.DropTable(
                name: "PanelKullanicilari");

            migrationBuilder.DropIndex(
                name: "IX_Mesajlar_GonderenId",
                table: "Mesajlar");

            migrationBuilder.DropIndex(
                name: "IX_Kullanicilar_BanlayanId",
                table: "Kullanicilar");

            migrationBuilder.DropColumn(
                name: "DurumZamani",
                table: "Mesajlar");

            migrationBuilder.DropColumn(
                name: "BanNedeni",
                table: "Kullanicilar");

            migrationBuilder.DropColumn(
                name: "BanZamani",
                table: "Kullanicilar");

            migrationBuilder.DropColumn(
                name: "BanlayanId",
                table: "Kullanicilar");

            migrationBuilder.DropColumn(
                name: "Banli",
                table: "Kullanicilar");
        }
    }
}

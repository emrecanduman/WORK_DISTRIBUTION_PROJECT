-- 003_state_machine_and_rank.sql
-- GorevAkis — Durum Makinesi Trigger'i, Optimistic Locking, Kesirli Sira & Reindex,
-- Atomik Ustlenme (IOG-08), Proje Notu Sifreleme (IOG-04) ve Arsivli Proje Korumasi

-- Yardimci: Proje arsivli mi kontrolu
CREATE OR REPLACE FUNCTION fn_proje_arsivli_mi(p_proje_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT COALESCE((SELECT arsivlendi_mi FROM proje WHERE id = p_proje_id), FALSE);
$$;

-- Yardimci: Sorumlu atama kisiti (FAZ 0 Revizyon 5)
-- Yalniz aktif ve o projede etkin Proje Uyesi veya Yonetici sorumlu olabilir
CREATE OR REPLACE FUNCTION fn_sorumlu_gecerli_mi(p_proje_id UUID, p_sorumlu_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM kullanici k
        WHERE k.id = p_sorumlu_id
          AND k.aktif_mi = TRUE
          AND (
              k.rol = 'Yonetici'
              OR EXISTS (
                  SELECT 1
                  FROM proje_uyesi pu
                  WHERE pu.proje_id = p_proje_id
                    AND pu.kullanici_id = p_sorumlu_id
                    AND pu.ayrilma_tarihi IS NULL
              )
          )
    );
$$;

-- 1) GOREV KARTI BEFORE INSERT TRIGGER
CREATE OR REPLACE FUNCTION fn_gorev_karti_before_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF fn_proje_arsivli_mi(NEW.proje_id) THEN
        RAISE EXCEPTION 'Arşivlenmiş projeye yeni görev kartı eklenemez'
            USING ERRCODE = 'P0001';
    END IF;

    IF NEW.sorumlu_id IS NOT NULL AND NOT fn_sorumlu_gecerli_mi(NEW.proje_id, NEW.sorumlu_id) THEN
        RAISE EXCEPTION 'Sorumlu yalnızca aktif ve bu projenin etkin bir Proje Üyesi veya Yönetici olabilir'
            USING ERRCODE = '22023';
    END IF;

    -- Yeni kart yalnizca Olusturuldu (sutun NULL) veya panoya eklenerek Yapilacak olabilir
    IF NEW.durum = 'Olusturuldu' THEN
        NEW.sutun := NULL;
        NEW.arsivlendi_mi := FALSE;
    ELSIF NEW.durum = 'Yapilacak' THEN
        NEW.sutun := 'Yapilacak';
        NEW.arsivlendi_mi := FALSE;
    ELSIF current_setting('app.seed_mode', true) = 'on' THEN
        -- Yalnizca demo/perf seed yuklemesinde diger baslangic durumlarina izin verilir
        IF NEW.durum IN ('Devam Ediyor', 'Tamamlandi') THEN
            NEW.sutun := NEW.durum;
            NEW.arsivlendi_mi := FALSE;
        ELSIF NEW.durum = 'Arsivlendi' THEN
            NEW.sutun := NULL;
            NEW.arsivlendi_mi := TRUE;
        ELSE
            RAISE EXCEPTION 'Yeni görev kartı yalnızca Oluşturuldu veya Yapılacak durumunda açılabilir'
                USING ERRCODE = 'P0001';
        END IF;
    ELSE
        RAISE EXCEPTION 'Yeni görev kartı yalnızca Oluşturuldu veya Yapılacak durumunda açılabilir'
            USING ERRCODE = 'P0001';
    END IF;

    NEW.versiyon := 1;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_gorev_karti_before_insert ON gorev_karti;
CREATE TRIGGER trg_gorev_karti_before_insert
    BEFORE INSERT ON gorev_karti
    FOR EACH ROW
    EXECUTE FUNCTION fn_gorev_karti_before_insert();

-- 2) GOREV KARTI BEFORE UPDATE TRIGGER (Durum Makinesi + Optimistic Locking)
CREATE OR REPLACE FUNCTION fn_gorev_karti_before_update()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF fn_proje_arsivli_mi(OLD.proje_id) THEN
        RAISE EXCEPTION 'Arşivlenmiş projede görev kartı değiştirilemez'
            USING ERRCODE = 'P0001';
    END IF;

    IF NEW.proje_id <> OLD.proje_id THEN
        RAISE EXCEPTION 'Görev kartının projesi değiştirilemez'
            USING ERRCODE = 'P0001';
    END IF;

    IF NEW.sorumlu_id IS NOT NULL
       AND (OLD.sorumlu_id IS NULL OR NEW.sorumlu_id <> OLD.sorumlu_id)
       AND NOT fn_sorumlu_gecerli_mi(NEW.proje_id, NEW.sorumlu_id) THEN
        RAISE EXCEPTION 'Sorumlu yalnızca aktif ve bu projenin etkin bir Proje Üyesi veya Yönetici olabilir'
            USING ERRCODE = '22023';
    END IF;

    -- Durum gecis matrisi (Tablo 6.1)
    IF NEW.durum <> OLD.durum THEN
        IF OLD.durum = 'Olusturuldu' AND NEW.durum = 'Yapilacak' THEN
            NEW.sutun := 'Yapilacak';
            NEW.arsivlendi_mi := FALSE;
        ELSIF OLD.durum = 'Yapilacak' AND NEW.durum = 'Devam Ediyor' THEN
            NEW.sutun := 'Devam Ediyor';
            NEW.arsivlendi_mi := FALSE;
        ELSIF OLD.durum = 'Yapilacak' AND NEW.durum = 'Tamamlandi' THEN
            RAISE EXCEPTION 'Kart önce Devam Ediyor sütununa taşınmalı'
                USING ERRCODE = 'P0001';
        ELSIF OLD.durum = 'Yapilacak' AND NEW.durum = 'Arsivlendi' THEN
            RAISE EXCEPTION 'Yalnızca Tamamlandı durumundaki kartlar arşivlenebilir'
                USING ERRCODE = 'P0001';
        ELSIF OLD.durum = 'Devam Ediyor' AND NEW.durum = 'Yapilacak' THEN
            NEW.sutun := 'Yapilacak';
            NEW.arsivlendi_mi := FALSE;
        ELSIF OLD.durum = 'Devam Ediyor' AND NEW.durum = 'Tamamlandi' THEN
            NEW.sutun := 'Tamamlandi';
            NEW.arsivlendi_mi := FALSE;
        ELSIF OLD.durum = 'Devam Ediyor' AND NEW.durum = 'Arsivlendi' THEN
            RAISE EXCEPTION 'Yalnızca Tamamlandı durumundaki kartlar arşivlenebilir'
                USING ERRCODE = 'P0001';
        ELSIF OLD.durum = 'Tamamlandi' AND NEW.durum = 'Devam Ediyor' THEN
            NEW.sutun := 'Devam Ediyor';
            NEW.arsivlendi_mi := FALSE;
        ELSIF OLD.durum = 'Tamamlandi' AND NEW.durum = 'Arsivlendi' THEN
            NEW.sutun := NULL;
            NEW.arsivlendi_mi := TRUE;
        ELSIF OLD.durum = 'Arsivlendi' AND NEW.durum = 'Tamamlandi' THEN
            NEW.sutun := 'Tamamlandi';
            NEW.arsivlendi_mi := FALSE;
        ELSIF NEW.durum = 'Silindi' THEN
            IF OLD.durum NOT IN ('Olusturuldu', 'Yapilacak', 'Arsivlendi') THEN
                RAISE EXCEPTION 'Bu durumdaki kart doğrudan silinemez; önce arşivlenmelidir'
                    USING ERRCODE = 'P0001';
            END IF;
            NEW.sutun := NULL;
        ELSE
            RAISE EXCEPTION 'İzin verilmeyen durum geçişi: % -> %', OLD.durum, NEW.durum
                USING ERRCODE = 'P0001';
        END IF;
    ELSE
        -- Ayni durum icinde sutun/arsiv tutarliligi
        IF OLD.durum = 'Arsivlendi' THEN
            RAISE EXCEPTION 'Arşivlenmiş kart düzenlenemez; önce geri yüklenmelidir'
                USING ERRCODE = 'P0001';
        ELSIF OLD.durum = 'Olusturuldu' THEN
            NEW.sutun := NULL;
        ELSE
            NEW.sutun := OLD.durum;
        END IF;
    END IF;

    -- FAZ 0 Revizyon 1: Optimistic Locking surum artirimi (reindex sirasinda surum artirilmaz — B3)
    IF current_setting('app.reindexing', true) = 'on'
       AND NEW.baslik = OLD.baslik
       AND NEW.not_metni = OLD.not_metni
       AND NEW.durum = OLD.durum
       AND NEW.sutun IS NOT DISTINCT FROM OLD.sutun
       AND NEW.sorumlu_id IS NOT DISTINCT FROM OLD.sorumlu_id
       AND NEW.son_tarih IS NOT DISTINCT FROM OLD.son_tarih
       AND NEW.arsivlendi_mi = OLD.arsivlendi_mi THEN
        NEW.versiyon := OLD.versiyon;
    ELSE
        NEW.versiyon := OLD.versiyon + 1;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_gorev_karti_before_update ON gorev_karti;
CREATE TRIGGER trg_gorev_karti_before_update
    BEFORE UPDATE ON gorev_karti
    FOR EACH ROW
    EXECUTE FUNCTION fn_gorev_karti_before_update();

-- 3) GOREV KARTI BEFORE DELETE TRIGGER
CREATE OR REPLACE FUNCTION fn_gorev_karti_before_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF fn_proje_arsivli_mi(OLD.proje_id) THEN
        RAISE EXCEPTION 'Arşivlenmiş projeden görev kartı silinemez'
            USING ERRCODE = 'P0001';
    END IF;

    IF OLD.durum NOT IN ('Olusturuldu', 'Yapilacak', 'Arsivlendi') THEN
        RAISE EXCEPTION 'Bu durumdaki kart doğrudan silinemez; önce arşivlenmelidir'
            USING ERRCODE = 'P0001';
    END IF;

    RETURN OLD;
END;
$$;

DROP TRIGGER IF EXISTS trg_gorev_karti_before_delete ON gorev_karti;
CREATE TRIGGER trg_gorev_karti_before_delete
    BEFORE DELETE ON gorev_karti
    FOR EACH ROW
    EXECUTE FUNCTION fn_gorev_karti_before_delete();

-- 4) ARSIVLI PROJE KORUMASI (proje_notu, alt_gorev, yorum)
CREATE OR REPLACE FUNCTION fn_arsivli_proje_notu_engelle()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_proje_id UUID;
BEGIN
    v_proje_id := COALESCE(NEW.proje_id, OLD.proje_id);
    IF fn_proje_arsivli_mi(v_proje_id) THEN
        RAISE EXCEPTION 'Arşivlenmiş projede proje notu değiştirilemez'
            USING ERRCODE = 'P0001';
    END IF;
    RETURN COALESCE(NEW, OLD);
END;
$$;

DROP TRIGGER IF EXISTS trg_proje_notu_arsiv_koruma ON proje_notu;
CREATE TRIGGER trg_proje_notu_arsiv_koruma
    BEFORE INSERT OR UPDATE OR DELETE ON proje_notu
    FOR EACH ROW
    EXECUTE FUNCTION fn_arsivli_proje_notu_engelle();

CREATE OR REPLACE FUNCTION fn_arsivli_kart_alt_kayit_engelle()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_kart_id UUID;
    v_proje_id UUID;
    v_kart_arsivli BOOLEAN;
BEGIN
    v_kart_id := COALESCE(NEW.kart_id, OLD.kart_id);
    SELECT proje_id, arsivlendi_mi INTO v_proje_id, v_kart_arsivli
    FROM gorev_karti
    WHERE id = v_kart_id;

    IF v_proje_id IS NOT NULL AND fn_proje_arsivli_mi(v_proje_id) THEN
        RAISE EXCEPTION 'Arşivlenmiş projede alt görev veya yorum değiştirilemez'
            USING ERRCODE = 'P0001';
    END IF;

    IF COALESCE(v_kart_arsivli, FALSE) THEN
        RAISE EXCEPTION 'Arşivlenmiş kartta alt görev veya yorum değiştirilemez; önce kart geri yüklenmelidir'
            USING ERRCODE = 'P0001';
    END IF;

    RETURN COALESCE(NEW, OLD);
END;
$$;

DROP TRIGGER IF EXISTS trg_alt_gorev_arsiv_koruma ON alt_gorev;
CREATE TRIGGER trg_alt_gorev_arsiv_koruma
    BEFORE INSERT OR UPDATE OR DELETE ON alt_gorev
    FOR EACH ROW
    EXECUTE FUNCTION fn_arsivli_kart_alt_kayit_engelle();

DROP TRIGGER IF EXISTS trg_yorum_arsiv_koruma ON yorum;
CREATE TRIGGER trg_yorum_arsiv_koruma
    BEFORE INSERT OR UPDATE OR DELETE ON yorum
    FOR EACH ROW
    EXECUTE FUNCTION fn_arsivli_kart_alt_kayit_engelle();

-- 5) KESIRLI SIRA VE OTOMATIK YENIDEN INDEKSLEME (R5)
CREATE OR REPLACE FUNCTION fn_gorev_karti_yeniden_indeksle(
    p_proje_id UUID,
    p_sutun VARCHAR
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM set_config('app.reindexing', 'on', true);
    BEGIN
        WITH sirali AS (
            SELECT id, ROW_NUMBER() OVER (ORDER BY sira ASC, olusturma_tarihi ASC, id ASC) AS rn
            FROM gorev_karti
            WHERE proje_id = p_proje_id
              AND sutun = p_sutun
              AND arsivlendi_mi = FALSE
        )
        UPDATE gorev_karti gk
        SET sira = sirali.rn * 1000.0
        FROM sirali
        WHERE gk.id = sirali.id;
    EXCEPTION WHEN OTHERS THEN
        PERFORM set_config('app.reindexing', 'off', true);
        RAISE;
    END;
    PERFORM set_config('app.reindexing', 'off', true);
END;
$$;

CREATE OR REPLACE FUNCTION fn_gorev_karti_hesapla_sira(
    p_proje_id UUID,
    p_sutun VARCHAR,
    p_ust_sira DOUBLE PRECISION,
    p_alt_sira DOUBLE PRECISION
)
RETURNS DOUBLE PRECISION
LANGUAGE plpgsql
AS $$
DECLARE
    v_yeni_sira DOUBLE PRECISION;
BEGIN
    IF p_ust_sira IS NULL AND p_alt_sira IS NULL THEN
        RETURN 1000.0;
    ELSIF p_ust_sira IS NULL THEN
        v_yeni_sira := p_alt_sira / 2.0;
        IF abs(p_alt_sira - v_yeni_sira) < 1e-6 THEN
            PERFORM fn_gorev_karti_yeniden_indeksle(p_proje_id, p_sutun);
            SELECT MIN(sira) / 2.0 INTO v_yeni_sira
            FROM gorev_karti
            WHERE proje_id = p_proje_id AND sutun = p_sutun AND arsivlendi_mi = FALSE;
        END IF;
        RETURN COALESCE(v_yeni_sira, 1000.0);
    ELSIF p_alt_sira IS NULL THEN
        RETURN p_ust_sira + 1000.0;
    ELSE
        IF abs(p_alt_sira - p_ust_sira) < 1e-6 THEN
            PERFORM fn_gorev_karti_yeniden_indeksle(p_proje_id, p_sutun);
            -- Yeniden indeksleme sonrasi en sona eklemeden cagiran tekrar hesaplayabilir; guvenli orta deger dondur
            SELECT (MAX(sira) + 1000.0) INTO v_yeni_sira
            FROM gorev_karti
            WHERE proje_id = p_proje_id AND sutun = p_sutun AND arsivlendi_mi = FALSE;
            RETURN COALESCE(v_yeni_sira, 1000.0);
        END IF;
        RETURN (p_ust_sira + p_alt_sira) / 2.0;
    END IF;
END;
$$;

-- 6) ATOMIK IS USTLENME FONKSIYONU (IOG-08)
CREATE OR REPLACE FUNCTION fn_gorev_karti_ustlen(
    p_kart_id UUID,
    p_kullanici_id UUID
)
RETURNS SETOF gorev_karti
LANGUAGE sql
AS $$
    UPDATE gorev_karti
    SET sorumlu_id = p_kullanici_id
    WHERE id = p_kart_id
      AND sorumlu_id IS NULL
      AND arsivlendi_mi = FALSE
    RETURNING *;
$$;

-- 7) PROJE NOTU PGCRYPTO SIFRELEME / COZME YARDIMCILARI (IOG-04)
CREATE OR REPLACE FUNCTION fn_proje_notu_sifrele(p_metin TEXT, p_anahtar TEXT)
RETURNS BYTEA
LANGUAGE sql
IMMUTABLE STRICT
AS $$
    SELECT pgp_sym_encrypt(p_metin, p_anahtar);
$$;

CREATE OR REPLACE FUNCTION fn_proje_notu_coz(p_sifreli BYTEA, p_anahtar TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE STRICT
AS $$
    SELECT pgp_sym_decrypt(p_sifreli, p_anahtar);
$$;

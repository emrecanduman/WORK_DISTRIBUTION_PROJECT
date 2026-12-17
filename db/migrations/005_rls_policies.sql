-- 005_rls_policies.sql
-- GorevAkis — 9 Tablonun Tamaminda FORCE ROW LEVEL SECURITY (IOG-04, R4)

-- =========================================================================
-- 1. RLS OTURUM BAGLAMI YARDIMCI FONKSIYONLARI (SECURITY DEFINER, recusion-safe)
-- =========================================================================
CREATE OR REPLACE FUNCTION app_current_user_id()
RETURNS UUID
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_val TEXT;
BEGIN
    v_val := NULLIF(trim(current_setting('app.current_user_id', true)), '');
    IF v_val IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN v_val::UUID;
EXCEPTION
    WHEN invalid_text_representation THEN
        RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION app_is_active_user()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM kullanici k
        WHERE k.id = app_current_user_id()
          AND k.aktif_mi = TRUE
    );
$$;

CREATE OR REPLACE FUNCTION app_is_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM kullanici k
        WHERE k.id = app_current_user_id()
          AND k.aktif_mi = TRUE
          AND k.rol = 'Yonetici'
    );
$$;

CREATE OR REPLACE FUNCTION app_is_project_member(p_proje_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT app_is_admin()
        OR EXISTS (
            SELECT 1
            FROM proje_uyesi pu
            JOIN kullanici k ON k.id = pu.kullanici_id
            WHERE pu.proje_id = p_proje_id
              AND pu.kullanici_id = app_current_user_id()
              AND pu.ayrilma_tarihi IS NULL
              AND k.aktif_mi = TRUE
        );
$$;

-- =========================================================================
-- 2. TUM 9 TABLODA ENABLE + FORCE ROW LEVEL SECURITY
-- =========================================================================
ALTER TABLE kullanici   ENABLE ROW LEVEL SECURITY;
ALTER TABLE kullanici   FORCE ROW LEVEL SECURITY;

ALTER TABLE davet       ENABLE ROW LEVEL SECURITY;
ALTER TABLE davet       FORCE ROW LEVEL SECURITY;

ALTER TABLE bildirim    ENABLE ROW LEVEL SECURITY;
ALTER TABLE bildirim    FORCE ROW LEVEL SECURITY;

ALTER TABLE proje       ENABLE ROW LEVEL SECURITY;
ALTER TABLE proje       FORCE ROW LEVEL SECURITY;

ALTER TABLE proje_uyesi ENABLE ROW LEVEL SECURITY;
ALTER TABLE proje_uyesi FORCE ROW LEVEL SECURITY;

ALTER TABLE proje_notu  ENABLE ROW LEVEL SECURITY;
ALTER TABLE proje_notu  FORCE ROW LEVEL SECURITY;

ALTER TABLE gorev_karti ENABLE ROW LEVEL SECURITY;
ALTER TABLE gorev_karti FORCE ROW LEVEL SECURITY;

ALTER TABLE alt_gorev   ENABLE ROW LEVEL SECURITY;
ALTER TABLE alt_gorev   FORCE ROW LEVEL SECURITY;

ALTER TABLE yorum       ENABLE ROW LEVEL SECURITY;
ALTER TABLE yorum       FORCE ROW LEVEL SECURITY;

-- =========================================================================
-- 3. POLITIKALAR (9 VARLIK)
-- =========================================================================

-- 3.1 KULLANICI
DROP POLICY IF EXISTS p_kullanici_select ON kullanici;
CREATE POLICY p_kullanici_select ON kullanici
    FOR SELECT
    USING (app_is_active_user());

DROP POLICY IF EXISTS p_kullanici_insert ON kullanici;
CREATE POLICY p_kullanici_insert ON kullanici
    FOR INSERT
    WITH CHECK (app_is_admin());

DROP POLICY IF EXISTS p_kullanici_update ON kullanici;
CREATE POLICY p_kullanici_update ON kullanici
    FOR UPDATE
    USING (app_is_admin() OR (app_is_active_user() AND id = app_current_user_id()))
    WITH CHECK (app_is_admin() OR (app_is_active_user() AND id = app_current_user_id()));

DROP POLICY IF EXISTS p_kullanici_delete ON kullanici;
CREATE POLICY p_kullanici_delete ON kullanici
    FOR DELETE
    USING (FALSE); -- Kullanici silinmez, pasif yapilir (Tablo 5.1)

-- B4: Standart kullanici kendi rol, aktif_mi, eposta veya guvenlik alanlarini yukseltemez
-- SECURITY INVOKER olarak calisir: API/dogrudan baglantida current_user = 'gorevakis_app',
-- SECURITY DEFINER kimlik fonksiyonlarinda ise current_user = 'gorevakis_admin' olur.
CREATE OR REPLACE FUNCTION fn_kullanici_before_update()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF current_user = 'gorevakis_app' AND NOT app_is_admin() THEN
        IF NEW.id IS DISTINCT FROM OLD.id
           OR NEW.eposta IS DISTINCT FROM OLD.eposta
           OR NEW.rol IS DISTINCT FROM OLD.rol
           OR NEW.aktif_mi IS DISTINCT FROM OLD.aktif_mi
           OR NEW.olusturma_tarihi IS DISTINCT FROM OLD.olusturma_tarihi
           OR NEW.parola_ozeti IS DISTINCT FROM OLD.parola_ozeti
           OR NEW.hatali_giris_sayisi IS DISTINCT FROM OLD.hatali_giris_sayisi
           OR NEW.kilit_bitis_tarihi IS DISTINCT FROM OLD.kilit_bitis_tarihi
           OR NEW.son_aktivite_tarihi IS DISTINCT FROM OLD.son_aktivite_tarihi
           OR NEW.oturum_versiyonu IS DISTINCT FROM OLD.oturum_versiyonu
           OR NEW.sifre_sifirlama_token_ozeti IS DISTINCT FROM OLD.sifre_sifirlama_token_ozeti
           OR NEW.sifre_sifirlama_son_gecerlilik IS DISTINCT FROM OLD.sifre_sifirlama_son_gecerlilik THEN
            RAISE EXCEPTION 'Bu kullanıcı alanlarını değiştirme yetkiniz bulunmuyor'
                USING ERRCODE = '42501';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_kullanici_before_update ON kullanici;
CREATE TRIGGER trg_kullanici_before_update
    BEFORE UPDATE ON kullanici
    FOR EACH ROW
    EXECUTE FUNCTION fn_kullanici_before_update();

-- 3.2 DAVET (Yalnizca Yonetici)
DROP POLICY IF EXISTS p_davet_select ON davet;
CREATE POLICY p_davet_select ON davet
    FOR SELECT
    USING (app_is_admin());

DROP POLICY IF EXISTS p_davet_insert ON davet;
CREATE POLICY p_davet_insert ON davet
    FOR INSERT
    WITH CHECK (app_is_admin());

DROP POLICY IF EXISTS p_davet_update ON davet;
CREATE POLICY p_davet_update ON davet
    FOR UPDATE
    USING (app_is_admin())
    WITH CHECK (app_is_admin());

DROP POLICY IF EXISTS p_davet_delete ON davet;
CREATE POLICY p_davet_delete ON davet
    FOR DELETE
    USING (FALSE); -- Davet silinmez, durumu izlenir (Tablo 5.1)

-- 3.3 BILDIRIM (Herkes yalnizca kendi bildirimlerini gorur ve okundu isaretler)
DROP POLICY IF EXISTS p_bildirim_select ON bildirim;
CREATE POLICY p_bildirim_select ON bildirim
    FOR SELECT
    USING (app_is_active_user() AND kullanici_id = app_current_user_id());

DROP POLICY IF EXISTS p_bildirim_insert ON bildirim;
CREATE POLICY p_bildirim_insert ON bildirim
    FOR INSERT
    WITH CHECK (
        tur = 'atama'
        AND EXISTS (
            SELECT 1
            FROM gorev_karti gk
            WHERE gk.id = kart_id
              AND app_is_project_member(gk.proje_id)
              AND (gk.sorumlu_id = kullanici_id OR app_is_admin())
              AND fn_sorumlu_gecerli_mi(gk.proje_id, kullanici_id)
        )
    );

DROP POLICY IF EXISTS p_bildirim_update ON bildirim;
CREATE POLICY p_bildirim_update ON bildirim
    FOR UPDATE
    USING (app_is_active_user() AND kullanici_id = app_current_user_id())
    WITH CHECK (app_is_active_user() AND kullanici_id = app_current_user_id());

DROP POLICY IF EXISTS p_bildirim_delete ON bildirim;
CREATE POLICY p_bildirim_delete ON bildirim
    FOR DELETE
    USING (app_is_admin());

-- 3.4 PROJE (Aktif kullanicilar okur; yalnizca Yonetici olusturur/gunceller; silinmez)
DROP POLICY IF EXISTS p_proje_select ON proje;
CREATE POLICY p_proje_select ON proje
    FOR SELECT
    USING (app_is_active_user());

DROP POLICY IF EXISTS p_proje_insert ON proje;
CREATE POLICY p_proje_insert ON proje
    FOR INSERT
    WITH CHECK (app_is_admin());

DROP POLICY IF EXISTS p_proje_update ON proje;
CREATE POLICY p_proje_update ON proje
    FOR UPDATE
    USING (app_is_admin())
    WITH CHECK (app_is_admin());

DROP POLICY IF EXISTS p_proje_delete ON proje;
CREATE POLICY p_proje_delete ON proje
    FOR DELETE
    USING (FALSE); -- Proje silinmez, arsivlenir (Tablo 5.1)

-- 3.5 PROJE UYESI (Aktif kullanicilar gorur; yalnizca Yonetici atar/cikarir; silinmez)
DROP POLICY IF EXISTS p_proje_uyesi_select ON proje_uyesi;
CREATE POLICY p_proje_uyesi_select ON proje_uyesi
    FOR SELECT
    USING (app_is_active_user());

DROP POLICY IF EXISTS p_proje_uyesi_insert ON proje_uyesi;
CREATE POLICY p_proje_uyesi_insert ON proje_uyesi
    FOR INSERT
    WITH CHECK (app_is_admin());

DROP POLICY IF EXISTS p_proje_uyesi_update ON proje_uyesi;
CREATE POLICY p_proje_uyesi_update ON proje_uyesi
    FOR UPDATE
    USING (app_is_admin())
    WITH CHECK (app_is_admin());

DROP POLICY IF EXISTS p_proje_uyesi_delete ON proje_uyesi;
CREATE POLICY p_proje_uyesi_delete ON proje_uyesi
    FOR DELETE
    USING (FALSE); -- Uye silinmez, ayrilma_tarihi yazilir (Tablo 5.1)

-- 3.6 PROJE NOTU (IOG-04: Yalnizca Yonetici ve etkin Proje Uyesi; Izleyici HIC ERISEMEZ)
DROP POLICY IF EXISTS p_proje_notu_select ON proje_notu;
CREATE POLICY p_proje_notu_select ON proje_notu
    FOR SELECT
    USING (app_is_project_member(proje_id));

DROP POLICY IF EXISTS p_proje_notu_insert ON proje_notu;
CREATE POLICY p_proje_notu_insert ON proje_notu
    FOR INSERT
    WITH CHECK (app_is_project_member(proje_id));

DROP POLICY IF EXISTS p_proje_notu_update ON proje_notu;
CREATE POLICY p_proje_notu_update ON proje_notu
    FOR UPDATE
    USING (app_is_project_member(proje_id))
    WITH CHECK (app_is_project_member(proje_id));

DROP POLICY IF EXISTS p_proje_notu_delete ON proje_notu;
CREATE POLICY p_proje_notu_delete ON proje_notu
    FOR DELETE
    USING (app_is_project_member(proje_id));

-- 3.7 GOREV KARTI (Aktif kullanicilar okur; yalnizca Yonetici ve etkin Proje Uyesi yazar/siler)
DROP POLICY IF EXISTS p_gorev_karti_select ON gorev_karti;
CREATE POLICY p_gorev_karti_select ON gorev_karti
    FOR SELECT
    USING (app_is_active_user());

DROP POLICY IF EXISTS p_gorev_karti_insert ON gorev_karti;
CREATE POLICY p_gorev_karti_insert ON gorev_karti
    FOR INSERT
    WITH CHECK (app_is_project_member(proje_id));

DROP POLICY IF EXISTS p_gorev_karti_update ON gorev_karti;
CREATE POLICY p_gorev_karti_update ON gorev_karti
    FOR UPDATE
    USING (app_is_project_member(proje_id))
    WITH CHECK (app_is_project_member(proje_id));

DROP POLICY IF EXISTS p_gorev_karti_delete ON gorev_karti;
CREATE POLICY p_gorev_karti_delete ON gorev_karti
    FOR DELETE
    USING (app_is_project_member(proje_id));

-- 3.8 ALT GOREV (Aktif kullanicilar okur; yalnizca Yonetici ve etkin Proje Uyesi yazar/siler)
DROP POLICY IF EXISTS p_alt_gorev_select ON alt_gorev;
CREATE POLICY p_alt_gorev_select ON alt_gorev
    FOR SELECT
    USING (app_is_active_user());

DROP POLICY IF EXISTS p_alt_gorev_insert ON alt_gorev;
CREATE POLICY p_alt_gorev_insert ON alt_gorev
    FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM gorev_karti gk
            WHERE gk.id = kart_id
              AND app_is_project_member(gk.proje_id)
        )
    );

DROP POLICY IF EXISTS p_alt_gorev_update ON alt_gorev;
CREATE POLICY p_alt_gorev_update ON alt_gorev
    FOR UPDATE
    USING (
        EXISTS (
            SELECT 1 FROM gorev_karti gk
            WHERE gk.id = kart_id
              AND app_is_project_member(gk.proje_id)
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM gorev_karti gk
            WHERE gk.id = kart_id
              AND app_is_project_member(gk.proje_id)
        )
    );

DROP POLICY IF EXISTS p_alt_gorev_delete ON alt_gorev;
CREATE POLICY p_alt_gorev_delete ON alt_gorev
    FOR DELETE
    USING (
        EXISTS (
            SELECT 1 FROM gorev_karti gk
            WHERE gk.id = kart_id
              AND app_is_project_member(gk.proje_id)
        )
    );

-- 3.9 YORUM (Aktif kullanicilar okur; etkin Proje Uyesi/Yonetici yazar; yalniz kendi yorumunu duzenler/siler)
DROP POLICY IF EXISTS p_yorum_select ON yorum;
CREATE POLICY p_yorum_select ON yorum
    FOR SELECT
    USING (app_is_active_user());

DROP POLICY IF EXISTS p_yorum_insert ON yorum;
CREATE POLICY p_yorum_insert ON yorum
    FOR INSERT
    WITH CHECK (
        yazan_id = app_current_user_id()
        AND EXISTS (
            SELECT 1 FROM gorev_karti gk
            WHERE gk.id = kart_id
              AND app_is_project_member(gk.proje_id)
        )
    );

DROP POLICY IF EXISTS p_yorum_update ON yorum;
CREATE POLICY p_yorum_update ON yorum
    FOR UPDATE
    USING (
        yazan_id = app_current_user_id()
        AND EXISTS (
            SELECT 1 FROM gorev_karti gk
            WHERE gk.id = kart_id
              AND app_is_project_member(gk.proje_id)
        )
    )
    WITH CHECK (
        yazan_id = app_current_user_id()
        AND EXISTS (
            SELECT 1 FROM gorev_karti gk
            WHERE gk.id = kart_id
              AND app_is_project_member(gk.proje_id)
        )
    );

DROP POLICY IF EXISTS p_yorum_delete ON yorum;
CREATE POLICY p_yorum_delete ON yorum
    FOR DELETE
    USING (
        yazan_id = app_current_user_id()
        AND EXISTS (
            SELECT 1 FROM gorev_karti gk
            WHERE gk.id = kart_id
              AND app_is_project_member(gk.proje_id)
        )
    );

-- =========================================================================
-- 4. GOREVAKIS_APP ROL IZINLERI (Minimum Yetki Ilkesi — B5)
-- =========================================================================
REVOKE ALL ON kullanici, davet FROM gorevakis_app;

GRANT SELECT (
    id, ad_soyad, eposta, telefon, rol, aktif_mi,
    atama_bildirimi_acik, teslim_bildirimi_acik, olusturma_tarihi,
    hatali_giris_sayisi, kilit_bitis_tarihi, oturum_versiyonu
) ON kullanici TO gorevakis_app;

GRANT UPDATE (
    ad_soyad, telefon, atama_bildirimi_acik, teslim_bildirimi_acik,
    eposta, rol, aktif_mi, hatali_giris_sayisi, kilit_bitis_tarihi, oturum_versiyonu
) ON kullanici TO gorevakis_app;

GRANT SELECT (
    id, davet_eden_id, eposta, son_gecerlilik, durum, olusturma_tarihi
) ON davet TO gorevakis_app;

GRANT INSERT, UPDATE ON davet TO gorevakis_app;

GRANT SELECT, INSERT, UPDATE, DELETE ON
    bildirim,
    proje,
    proje_uyesi,
    proje_notu,
    gorev_karti,
    alt_gorev,
    yorum
TO gorevakis_app;

GRANT EXECUTE ON FUNCTION
    app_current_user_id(),
    app_is_active_user(),
    app_is_admin(),
    app_is_project_member(UUID),
    fn_proje_arsivli_mi(UUID),
    fn_sorumlu_gecerli_mi(UUID, UUID),
    fn_gorev_karti_yeniden_indeksle(UUID, VARCHAR),
    fn_gorev_karti_hesapla_sira(UUID, VARCHAR, DOUBLE PRECISION, DOUBLE PRECISION),
    fn_gorev_karti_ustlen(UUID, UUID),
    fn_proje_notu_sifrele(TEXT, TEXT),
    fn_proje_notu_coz(BYTEA, TEXT)
TO gorevakis_app;

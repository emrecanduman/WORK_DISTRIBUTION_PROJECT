-- 006_auth_security_definer.sql
-- GorevAkis — NOBYPASSRLS (gorevakis_app) ile uyumlu dar kapsamli SECURITY DEFINER kimlik yardimcilari.
-- 9 tablodaki FORCE ROW LEVEL SECURITY politikalarini hic gevsetmez; yalnizca oturum oncesi
-- giris, kilit, davet kabul, sifre sifirlama, sifre degistirme/cikis ve 24s teslim hatirlatma akislarini destekler.

-- 1. E-posta ile kullanici bulma (yalnizca oturum oncesi sistem baglaminda)
CREATE OR REPLACE FUNCTION fn_auth_get_user_by_email(p_eposta TEXT)
RETURNS TABLE (
    id UUID,
    ad_soyad VARCHAR(120),
    eposta VARCHAR(255),
    telefon VARCHAR(30),
    rol VARCHAR(20),
    aktif_mi BOOLEAN,
    atama_bildirimi_acik BOOLEAN,
    teslim_bildirimi_acik BOOLEAN,
    parola_ozeti TEXT,
    hatali_giris_sayisi INTEGER,
    kilit_bitis_tarihi TIMESTAMPTZ,
    son_aktivite_tarihi TIMESTAMPTZ,
    oturum_versiyonu INTEGER
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    IF app_current_user_id() IS NOT NULL THEN
        RAISE EXCEPTION 'Bu fonksiyon aktif kullanıcı oturumu içinde çağrılamaz'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT k.id, k.ad_soyad, k.eposta, k.telefon, k.rol, k.aktif_mi,
           k.atama_bildirimi_acik, k.teslim_bildirimi_acik,
           k.parola_ozeti, k.hatali_giris_sayisi, k.kilit_bitis_tarihi,
           k.son_aktivite_tarihi, k.oturum_versiyonu
    FROM kullanici k
    WHERE lower(k.eposta) = lower(trim(p_eposta))
    LIMIT 1;
END;
$$;

-- 2. Oturum dogrulama icin kullanici bilgisi (JWT sub ile)
CREATE OR REPLACE FUNCTION fn_auth_get_session_user(p_user_id UUID)
RETURNS TABLE (
    id UUID,
    ad_soyad VARCHAR(120),
    eposta VARCHAR(255),
    telefon VARCHAR(30),
    rol VARCHAR(20),
    aktif_mi BOOLEAN,
    atama_bildirimi_acik BOOLEAN,
    teslim_bildirimi_acik BOOLEAN,
    son_aktivite_tarihi TIMESTAMPTZ,
    oturum_versiyonu INTEGER
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT k.id, k.ad_soyad, k.eposta, k.telefon, k.rol, k.aktif_mi,
           k.atama_bildirimi_acik, k.teslim_bildirimi_acik,
           k.son_aktivite_tarihi, k.oturum_versiyonu
    FROM kullanici k
    WHERE k.id = p_user_id
    LIMIT 1;
$$;

-- 3. Basarisiz giris sayaci artirma ve 5. denemede kilit (IOG-11)
CREATE OR REPLACE FUNCTION fn_auth_record_login_failure(
    p_user_id UUID,
    p_max_attempts INTEGER,
    p_lockout_minutes INTEGER
)
RETURNS TABLE (
    hatali_giris_sayisi INTEGER,
    kilit_bitis_tarihi TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_count INTEGER;
    v_lock TIMESTAMPTZ;
BEGIN
    IF app_current_user_id() IS NOT NULL THEN
        RAISE EXCEPTION 'Bu fonksiyon aktif kullanıcı oturumu içinde çağrılamaz'
            USING ERRCODE = '42501';
    END IF;

    UPDATE kullanici k
    SET hatali_giris_sayisi = CASE
            WHEN k.kilit_bitis_tarihi IS NOT NULL AND k.kilit_bitis_tarihi <= NOW()
                THEN 1
            ELSE k.hatali_giris_sayisi + 1
        END,
        kilit_bitis_tarihi = CASE
            WHEN (CASE WHEN k.kilit_bitis_tarihi IS NOT NULL AND k.kilit_bitis_tarihi <= NOW() THEN 1 ELSE k.hatali_giris_sayisi + 1 END) >= p_max_attempts
                THEN NOW() + (p_lockout_minutes || ' minutes')::INTERVAL
            ELSE NULL
        END
    WHERE k.id = p_user_id
    RETURNING k.hatali_giris_sayisi, k.kilit_bitis_tarihi INTO v_count, v_lock;

    RETURN QUERY SELECT v_count, v_lock;
END;
$$;

-- 4. Basarili giris: sayac ve kilidi sifirla, son_aktivite_tarihi guncelle
CREATE OR REPLACE FUNCTION fn_auth_record_login_success(p_user_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    IF app_current_user_id() IS NOT NULL THEN
        RAISE EXCEPTION 'Bu fonksiyon aktif kullanıcı oturumu içinde çağrılamaz'
            USING ERRCODE = '42501';
    END IF;

    UPDATE kullanici
    SET hatali_giris_sayisi = 0,
        kilit_bitis_tarihi = NULL,
        son_aktivite_tarihi = NOW()
    WHERE id = p_user_id;
END;
$$;

-- 5. Oturum aktivitesi guncelleme
CREATE OR REPLACE FUNCTION fn_auth_touch_activity(p_user_id UUID)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    UPDATE kullanici
    SET son_aktivite_tarihi = NOW()
    WHERE id = p_user_id AND aktif_mi = TRUE;
$$;

-- 6. Davet kabul (tek kullanimlik token ile kullanici olusturma / etkinlestirme)
CREATE OR REPLACE FUNCTION fn_auth_accept_invite(
    p_token_ozeti TEXT,
    p_ad_soyad VARCHAR(120),
    p_telefon VARCHAR(30),
    p_parola_ozeti TEXT
)
RETURNS TABLE (
    durum_kodu TEXT,
    kullanici_id UUID,
    eposta VARCHAR(255),
    rol VARCHAR(20)
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_davet davet%ROWTYPE;
    v_uid UUID;
BEGIN
    SELECT * INTO v_davet
    FROM davet
    WHERE token_ozeti = p_token_ozeti
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN QUERY SELECT 'NOT_FOUND'::TEXT, NULL::UUID, NULL::VARCHAR(255), NULL::VARCHAR(20);
        RETURN;
    END IF;

    IF v_davet.durum = 'Kabul Edildi' THEN
        RETURN QUERY SELECT 'ALREADY_USED'::TEXT, NULL::UUID, v_davet.eposta, NULL::VARCHAR(20);
        RETURN;
    END IF;

    IF v_davet.son_gecerlilik < NOW() OR v_davet.durum = 'Suresi Doldu' THEN
        UPDATE davet SET durum = 'Suresi Doldu' WHERE id = v_davet.id;
        RETURN QUERY SELECT 'EXPIRED'::TEXT, NULL::UUID, v_davet.eposta, NULL::VARCHAR(20);
        RETURN;
    END IF;

    IF EXISTS (SELECT 1 FROM kullanici WHERE lower(kullanici.eposta) = lower(v_davet.eposta)) THEN
        RETURN QUERY SELECT 'USER_EXISTS'::TEXT, NULL::UUID, v_davet.eposta, NULL::VARCHAR(20);
        RETURN;
    END IF;

    INSERT INTO kullanici (ad_soyad, eposta, telefon, rol, aktif_mi, parola_ozeti, son_aktivite_tarihi)
    VALUES (trim(p_ad_soyad), lower(trim(v_davet.eposta)), p_telefon, 'Standart', TRUE, p_parola_ozeti, NOW())
    RETURNING kullanici.id INTO v_uid;

    UPDATE davet SET durum = 'Kabul Edildi' WHERE id = v_davet.id;

    RETURN QUERY SELECT 'OK'::TEXT, v_uid, lower(trim(v_davet.eposta))::VARCHAR(255), 'Standart'::VARCHAR(20);
END;
$$;

-- 7. Sifre sifirlama token kaydetme (yalnizca oturum oncesi sistem baglaminda)
CREATE OR REPLACE FUNCTION fn_auth_set_reset_token(
    p_user_id UUID,
    p_token_ozeti TEXT,
    p_ttl_minutes INTEGER DEFAULT 60
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    IF app_current_user_id() IS NOT NULL THEN
        RAISE EXCEPTION 'Bu fonksiyon aktif kullanıcı oturumu içinde çağrılamaz'
            USING ERRCODE = '42501';
    END IF;

    UPDATE kullanici
    SET sifre_sifirlama_token_ozeti = p_token_ozeti,
        sifre_sifirlama_son_gecerlilik = NOW() + (p_ttl_minutes || ' minutes')::INTERVAL
    WHERE id = p_user_id AND aktif_mi = TRUE;
END;
$$;

-- 8. Sifre sifirlama onaylama (tek kullanimlik token, kilit ve oturum sifirlama)
DROP FUNCTION IF EXISTS fn_auth_confirm_reset(TEXT, TEXT);
CREATE OR REPLACE FUNCTION fn_auth_confirm_reset(
    p_token_ozeti TEXT,
    p_yeni_parola_ozeti TEXT
)
RETURNS TABLE (
    durum_kodu TEXT,
    kullanici_id UUID
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_user kullanici%ROWTYPE;
BEGIN
    SELECT * INTO v_user
    FROM kullanici
    WHERE sifre_sifirlama_token_ozeti = p_token_ozeti
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN QUERY SELECT 'NOT_FOUND'::TEXT, NULL::UUID;
        RETURN;
    END IF;

    IF NOT v_user.aktif_mi THEN
        RETURN QUERY SELECT 'INACTIVE'::TEXT, v_user.id;
        RETURN;
    END IF;

    IF v_user.sifre_sifirlama_son_gecerlilik IS NULL OR v_user.sifre_sifirlama_son_gecerlilik < NOW() THEN
        UPDATE kullanici
        SET sifre_sifirlama_token_ozeti = NULL,
            sifre_sifirlama_son_gecerlilik = NULL
        WHERE id = v_user.id;
        RETURN QUERY SELECT 'EXPIRED'::TEXT, v_user.id;
        RETURN;
    END IF;

    UPDATE kullanici
    SET parola_ozeti = p_yeni_parola_ozeti,
        hatali_giris_sayisi = 0,
        kilit_bitis_tarihi = NULL,
        sifre_sifirlama_token_ozeti = NULL,
        sifre_sifirlama_son_gecerlilik = NULL,
        oturum_versiyonu = oturum_versiyonu + 1
    WHERE id = v_user.id;

    RETURN QUERY SELECT 'OK'::TEXT, v_user.id;
END;
$$;

-- 9. Oturum sahibinin kendi parola ozetini okumasi (B4/B5 uyumlu dar yardimci)
CREATE OR REPLACE FUNCTION fn_auth_get_own_password_hash()
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_uid UUID;
    v_hash TEXT;
BEGIN
    v_uid := app_current_user_id();
    IF v_uid IS NULL OR NOT app_is_active_user() THEN
        RAISE EXCEPTION 'Aktif kullanıcı oturumu gerekli'
            USING ERRCODE = '42501';
    END IF;

    SELECT parola_ozeti INTO v_hash
    FROM kullanici
    WHERE id = v_uid;

    RETURN v_hash;
END;
$$;

-- 10. Oturum sahibinin kendi sifresini degistirmesi ve oturum_versiyonu artirmasi (B1/B4/B5)
CREATE OR REPLACE FUNCTION fn_auth_change_password(p_yeni_parola_ozeti TEXT)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_uid UUID;
    v_new_ver INTEGER;
BEGIN
    v_uid := app_current_user_id();
    IF v_uid IS NULL OR NOT app_is_active_user() THEN
        RAISE EXCEPTION 'Aktif kullanıcı oturumu gerekli'
            USING ERRCODE = '42501';
    END IF;

    UPDATE kullanici
    SET parola_ozeti = p_yeni_parola_ozeti,
        oturum_versiyonu = oturum_versiyonu + 1
    WHERE id = v_uid
    RETURNING oturum_versiyonu INTO v_new_ver;

    RETURN v_new_ver;
END;
$$;

-- 11. Oturum sahibinin guvenli cikisi (B4/B8)
CREATE OR REPLACE FUNCTION fn_auth_logout()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_uid UUID;
BEGIN
    v_uid := app_current_user_id();
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Aktif kullanıcı oturumu gerekli'
            USING ERRCODE = '42501';
    END IF;

    UPDATE kullanici
    SET oturum_versiyonu = oturum_versiyonu + 1
    WHERE id = v_uid;
END;
$$;

-- 12. 24 saat teslim hatirlatmasi icin sistem sorgusu (yalnizca sistem baglaminda)
CREATE OR REPLACE FUNCTION fn_system_due_soon_cards()
RETURNS TABLE (
    kart_id UUID,
    kart_baslik VARCHAR(100),
    son_tarih TIMESTAMPTZ,
    kullanici_id UUID,
    kullanici_eposta VARCHAR(255),
    kullanici_ad VARCHAR(120)
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    IF app_current_user_id() IS NOT NULL THEN
        RAISE EXCEPTION 'Bu fonksiyon aktif kullanıcı oturumu içinde çağrılamaz'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT gk.id, gk.baslik, gk.son_tarih, k.id, k.eposta, k.ad_soyad
    FROM gorev_karti gk
    JOIN kullanici k ON k.id = gk.sorumlu_id
    JOIN proje p ON p.id = gk.proje_id
    WHERE gk.arsivlendi_mi = FALSE
      AND p.arsivlendi_mi = FALSE
      AND gk.durum IN ('Yapilacak', 'Devam Ediyor')
      AND gk.son_tarih IS NOT NULL
      AND gk.son_tarih > NOW()
      AND gk.son_tarih <= NOW() + INTERVAL '24 hours'
      AND k.aktif_mi = TRUE
      AND k.teslim_bildirimi_acik = TRUE
      AND NOT EXISTS (
          SELECT 1 FROM bildirim b
          WHERE b.kart_id = gk.id
            AND b.kullanici_id = k.id
            AND b.tur = 'teslim'
            AND b.olusturma_tarihi >= NOW() - INTERVAL '24 hours'
      );
END;
$$;

-- 13. 24 saat teslim bildirimi ekleme (yalnizca sistem baglaminda ve dogrulanmis kart icin)
CREATE OR REPLACE FUNCTION fn_system_insert_due_notification(
    p_kullanici_id UUID,
    p_kart_id UUID,
    p_mesaj TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    IF app_current_user_id() IS NOT NULL THEN
        RAISE EXCEPTION 'Bu fonksiyon aktif kullanıcı oturumu içinde çağrılamaz'
            USING ERRCODE = '42501';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM gorev_karti gk
        JOIN proje p ON p.id = gk.proje_id
        JOIN kullanici k ON k.id = gk.sorumlu_id
        WHERE gk.id = p_kart_id
          AND gk.sorumlu_id = p_kullanici_id
          AND gk.arsivlendi_mi = FALSE
          AND p.arsivlendi_mi = FALSE
          AND gk.durum IN ('Yapilacak', 'Devam Ediyor')
          AND gk.son_tarih IS NOT NULL
          AND gk.son_tarih > NOW()
          AND gk.son_tarih <= NOW() + INTERVAL '24 hours'
          AND k.aktif_mi = TRUE
          AND k.teslim_bildirimi_acik = TRUE
    ) THEN
        RAISE EXCEPTION 'Teslim bildirimi koşullarını sağlayan kart bulunamadı'
            USING ERRCODE = '42501';
    END IF;

    INSERT INTO bildirim (kullanici_id, kart_id, tur, mesaj, okundu_mu)
    VALUES (p_kullanici_id, p_kart_id, 'teslim', p_mesaj, FALSE);
END;
$$;

GRANT EXECUTE ON FUNCTION
    fn_auth_get_user_by_email(TEXT),
    fn_auth_get_session_user(UUID),
    fn_auth_record_login_failure(UUID, INTEGER, INTEGER),
    fn_auth_record_login_success(UUID),
    fn_auth_touch_activity(UUID),
    fn_auth_accept_invite(TEXT, VARCHAR, VARCHAR, TEXT),
    fn_auth_set_reset_token(UUID, TEXT, INTEGER),
    fn_auth_confirm_reset(TEXT, TEXT),
    fn_auth_get_own_password_hash(),
    fn_auth_change_password(TEXT),
    fn_auth_logout(),
    fn_system_due_soon_cards(),
    fn_system_insert_due_notification(UUID, UUID, TEXT)
TO gorevakis_app;

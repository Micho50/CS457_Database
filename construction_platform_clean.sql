--
-- PostgreSQL database dump
--

\restrict R217rmJ5eN3tzEFmIxQWowRy31do9cXAMf0oMHUfACxs5ZEUKPrmCSRL6VPqQvP

-- Dumped from database version 18.3
-- Dumped by pg_dump version 18.2

-- Started on 2026-04-25 17:05:23

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- TOC entry 884 (class 1247 OID 16624)
-- Name: bid_status; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.bid_status AS ENUM (
    'PENDING',
    'ACCEPTED',
    'REJECTED'
);


ALTER TYPE public.bid_status OWNER TO postgres;

--
-- TOC entry 890 (class 1247 OID 16644)
-- Name: payment_status; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.payment_status AS ENUM (
    'PENDING',
    'PAID',
    'FAILED'
);


ALTER TYPE public.payment_status OWNER TO postgres;

--
-- TOC entry 887 (class 1247 OID 16632)
-- Name: project_status; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.project_status AS ENUM (
    'CREATED',
    'IN_PROGRESS',
    'COMPLETED',
    'CLOSED',
    'CANCELLED'
);


ALTER TYPE public.project_status OWNER TO postgres;

--
-- TOC entry 881 (class 1247 OID 16614)
-- Name: request_status; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.request_status AS ENUM (
    'OPEN',
    'IN_REVIEW',
    'ASSIGNED',
    'CANCELLED'
);


ALTER TYPE public.request_status OWNER TO postgres;

--
-- TOC entry 878 (class 1247 OID 16604)
-- Name: user_role; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.user_role AS ENUM (
    'CLIENT',
    'CONTRACTOR',
    'REPRESENTATIVE',
    'ADMIN'
);


ALTER TYPE public.user_role OWNER TO postgres;

--
-- TOC entry 255 (class 1255 OID 16908)
-- Name: audit_table_changes(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.audit_table_changes() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    rec_id integer;
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF TG_TABLE_NAME = 'projects' THEN
            rec_id := OLD.project_id;
        ELSIF TG_TABLE_NAME = 'payments' THEN
            rec_id := OLD.payment_id;
        ELSIF TG_TABLE_NAME = 'contracts' THEN
            rec_id := OLD.contract_id;
        END IF;

        INSERT INTO audit_logs(user_id, action, table_name, record_id, old_data, new_data)
        VALUES (NULL, TG_OP, TG_TABLE_NAME, rec_id, to_jsonb(OLD), NULL);

        RETURN OLD;
    ELSE
        IF TG_TABLE_NAME = 'projects' THEN
            rec_id := NEW.project_id;
        ELSIF TG_TABLE_NAME = 'payments' THEN
            rec_id := NEW.payment_id;
        ELSIF TG_TABLE_NAME = 'contracts' THEN
            rec_id := NEW.contract_id;
        END IF;

        INSERT INTO audit_logs(user_id, action, table_name, record_id, old_data, new_data)
        VALUES (NULL, TG_OP, TG_TABLE_NAME, rec_id, to_jsonb(OLD), to_jsonb(NEW));

        RETURN NEW;
    END IF;
END;
$$;


ALTER FUNCTION public.audit_table_changes() OWNER TO postgres;

--
-- TOC entry 238 (class 1255 OID 16884)
-- Name: create_project_after_bid_acceptance(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.create_project_after_bid_acceptance() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    req_client INT;
BEGIN
    IF NEW.status = 'ACCEPTED' AND OLD.status <> 'ACCEPTED' THEN

        SELECT client_id INTO req_client
        FROM service_requests
        WHERE request_id = NEW.request_id;

        INSERT INTO projects (
            request_id,
            accepted_bid_id,
            client_id,
            contractor_id,
            start_date,
            end_date
        )
        VALUES (
            NEW.request_id,
            NEW.bid_id,
            req_client,
            NEW.contractor_id,
            NEW.proposed_start_date,
            NEW.proposed_end_date
        );

        UPDATE service_requests
        SET status = 'ASSIGNED'
        WHERE request_id = NEW.request_id;

        UPDATE bids
        SET status = 'REJECTED'
        WHERE request_id = NEW.request_id
          AND bid_id <> NEW.bid_id;
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.create_project_after_bid_acceptance() OWNER TO postgres;

--
-- TOC entry 243 (class 1255 OID 16912)
-- Name: update_completed_projects(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.update_completed_projects() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NEW.status IN ('COMPLETED', 'CLOSED') THEN
        UPDATE contractor_profiles
        SET completed_projects = (
            SELECT COUNT(*)
            FROM projects
            WHERE contractor_id = NEW.contractor_id
              AND status IN ('COMPLETED', 'CLOSED')
        )
        WHERE contractor_id = NEW.contractor_id;
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.update_completed_projects() OWNER TO postgres;

--
-- TOC entry 239 (class 1255 OID 16886)
-- Name: update_contractor_rating(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.update_contractor_rating() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    UPDATE contractor_profiles
    SET average_rating = (
        SELECT ROUND(AVG(rating)::numeric, 2)
        FROM reviews
        WHERE contractor_id = NEW.contractor_id
    )
    WHERE contractor_id = NEW.contractor_id;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.update_contractor_rating() OWNER TO postgres;

--
-- TOC entry 241 (class 1255 OID 16904)
-- Name: validate_contractor_role(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.validate_contractor_role() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    actual_role user_role;
BEGIN
    SELECT role INTO actual_role
    FROM users
    WHERE user_id = NEW.contractor_id;

    IF actual_role <> 'CONTRACTOR' THEN
        RAISE EXCEPTION 'User must have CONTRACTOR role';
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.validate_contractor_role() OWNER TO postgres;

--
-- TOC entry 242 (class 1255 OID 16906)
-- Name: validate_representative_role(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.validate_representative_role() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    actual_role user_role;
BEGIN
    SELECT role INTO actual_role
    FROM users
    WHERE user_id = NEW.representative_id;

    IF actual_role <> 'REPRESENTATIVE' THEN
        RAISE EXCEPTION 'User must have REPRESENTATIVE role';
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.validate_representative_role() OWNER TO postgres;

--
-- TOC entry 256 (class 1255 OID 16917)
-- Name: validate_review_project_completed(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.validate_review_project_completed() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    project_state project_status;
BEGIN
    SELECT status INTO project_state
    FROM projects
    WHERE project_id = NEW.project_id;

    IF project_state NOT IN ('COMPLETED', 'CLOSED') THEN
        RAISE EXCEPTION 'Reviews can only be added for completed or closed projects';
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.validate_review_project_completed() OWNER TO postgres;

--
-- TOC entry 240 (class 1255 OID 16902)
-- Name: validate_user_role(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.validate_user_role() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    actual_role user_role;
BEGIN
    SELECT role INTO actual_role
    FROM users
    WHERE user_id = NEW.client_id;

    IF TG_TABLE_NAME = 'client_profiles' AND actual_role <> 'CLIENT' THEN
        RAISE EXCEPTION 'User must have CLIENT role';
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.validate_user_role() OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- TOC entry 237 (class 1259 OID 16868)
-- Name: audit_logs; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.audit_logs (
    audit_id integer NOT NULL,
    user_id integer,
    action character varying(100) NOT NULL,
    table_name character varying(100),
    record_id integer,
    old_data jsonb,
    new_data jsonb,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.audit_logs OWNER TO postgres;

--
-- TOC entry 236 (class 1259 OID 16867)
-- Name: audit_logs_audit_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.audit_logs_audit_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.audit_logs_audit_id_seq OWNER TO postgres;

--
-- TOC entry 5196 (class 0 OID 0)
-- Dependencies: 236
-- Name: audit_logs_audit_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.audit_logs_audit_id_seq OWNED BY public.audit_logs.audit_id;


--
-- TOC entry 227 (class 1259 OID 16730)
-- Name: bids; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.bids (
    bid_id integer NOT NULL,
    request_id integer NOT NULL,
    contractor_id integer NOT NULL,
    representative_id integer,
    proposed_cost numeric(12,2) NOT NULL,
    proposed_start_date date,
    proposed_end_date date,
    conditions text,
    status public.bid_status DEFAULT 'PENDING'::public.bid_status,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT bids_proposed_cost_check CHECK ((proposed_cost >= (0)::numeric)),
    CONSTRAINT chk_bid_dates CHECK (((proposed_start_date IS NULL) OR (proposed_end_date IS NULL) OR (proposed_end_date >= proposed_start_date)))
);


ALTER TABLE public.bids OWNER TO postgres;

--
-- TOC entry 226 (class 1259 OID 16729)
-- Name: bids_bid_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.bids_bid_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.bids_bid_id_seq OWNER TO postgres;

--
-- TOC entry 5197 (class 0 OID 0)
-- Dependencies: 226
-- Name: bids_bid_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.bids_bid_id_seq OWNED BY public.bids.bid_id;


--
-- TOC entry 221 (class 1259 OID 16668)
-- Name: client_profiles; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.client_profiles (
    client_id integer NOT NULL,
    address text,
    client_type character varying(50),
    CONSTRAINT client_profiles_client_type_check CHECK (((client_type)::text = ANY ((ARRAY['Residential'::character varying, 'Commercial'::character varying])::text[])))
);


ALTER TABLE public.client_profiles OWNER TO postgres;

--
-- TOC entry 222 (class 1259 OID 16682)
-- Name: contractor_profiles; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.contractor_profiles (
    contractor_id integer NOT NULL,
    company_name character varying(150),
    specialization character varying(100),
    license_number character varying(100),
    average_rating numeric(3,2) DEFAULT 0,
    completed_projects integer DEFAULT 0
);


ALTER TABLE public.contractor_profiles OWNER TO postgres;

--
-- TOC entry 231 (class 1259 OID 16800)
-- Name: contracts; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.contracts (
    contract_id integer NOT NULL,
    project_id integer NOT NULL,
    contract_terms text NOT NULL,
    is_validated boolean DEFAULT false,
    validated_at timestamp without time zone
);


ALTER TABLE public.contracts OWNER TO postgres;

--
-- TOC entry 230 (class 1259 OID 16799)
-- Name: contracts_contract_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.contracts_contract_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.contracts_contract_id_seq OWNER TO postgres;

--
-- TOC entry 5198 (class 0 OID 0)
-- Dependencies: 230
-- Name: contracts_contract_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.contracts_contract_id_seq OWNED BY public.contracts.contract_id;


--
-- TOC entry 233 (class 1259 OID 16820)
-- Name: payments; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.payments (
    payment_id integer NOT NULL,
    project_id integer NOT NULL,
    amount numeric(12,2) NOT NULL,
    payment_status public.payment_status DEFAULT 'PENDING'::public.payment_status,
    payment_date timestamp without time zone,
    CONSTRAINT payments_amount_check CHECK ((amount >= (0)::numeric))
);


ALTER TABLE public.payments OWNER TO postgres;

--
-- TOC entry 232 (class 1259 OID 16819)
-- Name: payments_payment_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.payments_payment_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.payments_payment_id_seq OWNER TO postgres;

--
-- TOC entry 5199 (class 0 OID 0)
-- Dependencies: 232
-- Name: payments_payment_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.payments_payment_id_seq OWNED BY public.payments.payment_id;


--
-- TOC entry 229 (class 1259 OID 16762)
-- Name: projects; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.projects (
    project_id integer NOT NULL,
    request_id integer NOT NULL,
    accepted_bid_id integer NOT NULL,
    client_id integer NOT NULL,
    contractor_id integer NOT NULL,
    status public.project_status DEFAULT 'CREATED'::public.project_status,
    start_date date,
    end_date date,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_project_dates CHECK (((start_date IS NULL) OR (end_date IS NULL) OR (end_date >= start_date)))
);


ALTER TABLE public.projects OWNER TO postgres;

--
-- TOC entry 228 (class 1259 OID 16761)
-- Name: projects_project_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.projects_project_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.projects_project_id_seq OWNER TO postgres;

--
-- TOC entry 5200 (class 0 OID 0)
-- Dependencies: 228
-- Name: projects_project_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.projects_project_id_seq OWNED BY public.projects.project_id;


--
-- TOC entry 223 (class 1259 OID 16695)
-- Name: representative_profiles; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.representative_profiles (
    representative_id integer NOT NULL,
    agency_name character varying(150)
);


ALTER TABLE public.representative_profiles OWNER TO postgres;

--
-- TOC entry 235 (class 1259 OID 16836)
-- Name: reviews; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.reviews (
    review_id integer NOT NULL,
    project_id integer NOT NULL,
    client_id integer NOT NULL,
    contractor_id integer NOT NULL,
    rating integer NOT NULL,
    comment text,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT reviews_rating_check CHECK (((rating >= 1) AND (rating <= 5)))
);


ALTER TABLE public.reviews OWNER TO postgres;

--
-- TOC entry 234 (class 1259 OID 16835)
-- Name: reviews_review_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.reviews_review_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.reviews_review_id_seq OWNER TO postgres;

--
-- TOC entry 5201 (class 0 OID 0)
-- Dependencies: 234
-- Name: reviews_review_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.reviews_review_id_seq OWNED BY public.reviews.review_id;


--
-- TOC entry 225 (class 1259 OID 16707)
-- Name: service_requests; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.service_requests (
    request_id integer NOT NULL,
    client_id integer NOT NULL,
    title character varying(150) NOT NULL,
    description text NOT NULL,
    service_type character varying(100) NOT NULL,
    location text NOT NULL,
    estimated_budget numeric(12,2),
    desired_start_date date,
    desired_end_date date,
    status public.request_status DEFAULT 'OPEN'::public.request_status,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_service_request_dates CHECK (((desired_start_date IS NULL) OR (desired_end_date IS NULL) OR (desired_end_date >= desired_start_date))),
    CONSTRAINT service_requests_estimated_budget_check CHECK ((estimated_budget >= (0)::numeric))
);


ALTER TABLE public.service_requests OWNER TO postgres;

--
-- TOC entry 224 (class 1259 OID 16706)
-- Name: service_requests_request_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.service_requests_request_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.service_requests_request_id_seq OWNER TO postgres;

--
-- TOC entry 5202 (class 0 OID 0)
-- Dependencies: 224
-- Name: service_requests_request_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.service_requests_request_id_seq OWNED BY public.service_requests.request_id;


--
-- TOC entry 220 (class 1259 OID 16652)
-- Name: users; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.users (
    user_id integer NOT NULL,
    full_name character varying(100) NOT NULL,
    email character varying(150) NOT NULL,
    password_hash text NOT NULL,
    role public.user_role NOT NULL,
    phone character varying(30),
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE public.users OWNER TO postgres;

--
-- TOC entry 219 (class 1259 OID 16651)
-- Name: users_user_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.users_user_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.users_user_id_seq OWNER TO postgres;

--
-- TOC entry 5203 (class 0 OID 0)
-- Dependencies: 219
-- Name: users_user_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.users_user_id_seq OWNED BY public.users.user_id;


--
-- TOC entry 4945 (class 2604 OID 16871)
-- Name: audit_logs audit_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_logs ALTER COLUMN audit_id SET DEFAULT nextval('public.audit_logs_audit_id_seq'::regclass);


--
-- TOC entry 4933 (class 2604 OID 16733)
-- Name: bids bid_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bids ALTER COLUMN bid_id SET DEFAULT nextval('public.bids_bid_id_seq'::regclass);


--
-- TOC entry 4939 (class 2604 OID 16803)
-- Name: contracts contract_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.contracts ALTER COLUMN contract_id SET DEFAULT nextval('public.contracts_contract_id_seq'::regclass);


--
-- TOC entry 4941 (class 2604 OID 16823)
-- Name: payments payment_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payments ALTER COLUMN payment_id SET DEFAULT nextval('public.payments_payment_id_seq'::regclass);


--
-- TOC entry 4936 (class 2604 OID 16765)
-- Name: projects project_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.projects ALTER COLUMN project_id SET DEFAULT nextval('public.projects_project_id_seq'::regclass);


--
-- TOC entry 4943 (class 2604 OID 16839)
-- Name: reviews review_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.reviews ALTER COLUMN review_id SET DEFAULT nextval('public.reviews_review_id_seq'::regclass);


--
-- TOC entry 4930 (class 2604 OID 16710)
-- Name: service_requests request_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.service_requests ALTER COLUMN request_id SET DEFAULT nextval('public.service_requests_request_id_seq'::regclass);


--
-- TOC entry 4926 (class 2604 OID 16655)
-- Name: users user_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users ALTER COLUMN user_id SET DEFAULT nextval('public.users_user_id_seq'::regclass);


--
-- TOC entry 5190 (class 0 OID 16868)
-- Dependencies: 237
-- Data for Name: audit_logs; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.audit_logs (audit_id, user_id, action, table_name, record_id, old_data, new_data, created_at) FROM stdin;
1	\N	UPDATE	projects	1	{"status": "CREATED", "end_date": "2026-05-12", "client_id": 1, "created_at": "2026-04-25T15:53:46.052147", "project_id": 1, "request_id": 1, "start_date": "2026-05-03", "contractor_id": 4, "accepted_bid_id": 1}	{"status": "COMPLETED", "end_date": "2026-05-12", "client_id": 1, "created_at": "2026-04-25T15:53:46.052147", "project_id": 1, "request_id": 1, "start_date": "2026-05-03", "contractor_id": 4, "accepted_bid_id": 1}	2026-04-25 15:55:20.643049
\.


--
-- TOC entry 5180 (class 0 OID 16730)
-- Dependencies: 227
-- Data for Name: bids; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.bids (bid_id, request_id, contractor_id, representative_id, proposed_cost, proposed_start_date, proposed_end_date, conditions, status, created_at) FROM stdin;
1	1	4	5	4500.00	2026-05-03	2026-05-12	Materials included. Work guaranteed for 1 year.	ACCEPTED	2026-04-25 15:53:35.757681
\.


--
-- TOC entry 5174 (class 0 OID 16668)
-- Dependencies: 221
-- Data for Name: client_profiles; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.client_profiles (client_id, address, client_type) FROM stdin;
1	123 Main Street, Montreal	Residential
\.


--
-- TOC entry 5175 (class 0 OID 16682)
-- Dependencies: 222
-- Data for Name: contractor_profiles; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.contractor_profiles (contractor_id, company_name, specialization, license_number, average_rating, completed_projects) FROM stdin;
4	BuildPro Inc.	Roofing	LIC-2026-001	5.00	1
\.


--
-- TOC entry 5184 (class 0 OID 16800)
-- Dependencies: 231
-- Data for Name: contracts; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.contracts (contract_id, project_id, contract_terms, is_validated, validated_at) FROM stdin;
1	1	The contractor agrees to complete the roofing repair according to the accepted bid conditions.	t	2026-04-25 15:54:07.482386
\.


--
-- TOC entry 5186 (class 0 OID 16820)
-- Dependencies: 233
-- Data for Name: payments; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.payments (payment_id, project_id, amount, payment_status, payment_date) FROM stdin;
1	1	4500.00	PAID	2026-04-25 15:54:17.143253
\.


--
-- TOC entry 5182 (class 0 OID 16762)
-- Dependencies: 229
-- Data for Name: projects; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.projects (project_id, request_id, accepted_bid_id, client_id, contractor_id, status, start_date, end_date, created_at) FROM stdin;
1	1	1	1	4	COMPLETED	2026-05-03	2026-05-12	2026-04-25 15:53:46.052147
\.


--
-- TOC entry 5176 (class 0 OID 16695)
-- Dependencies: 223
-- Data for Name: representative_profiles; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.representative_profiles (representative_id, agency_name) FROM stdin;
5	Construction Connect Agency
\.


--
-- TOC entry 5188 (class 0 OID 16836)
-- Dependencies: 235
-- Data for Name: reviews; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.reviews (review_id, project_id, client_id, contractor_id, rating, comment, created_at) FROM stdin;
1	1	1	4	5	Excellent work. The project was completed on time and within budget.	2026-04-25 15:55:35.969699
\.


--
-- TOC entry 5178 (class 0 OID 16707)
-- Dependencies: 225
-- Data for Name: service_requests; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.service_requests (request_id, client_id, title, description, service_type, location, estimated_budget, desired_start_date, desired_end_date, status, created_at) FROM stdin;
1	1	Roof repair for residential house	Client needs roof repair due to water leakage.	Roofing	Montreal	5000.00	2026-05-01	2026-05-15	ASSIGNED	2026-04-25 15:53:26.71328
\.


--
-- TOC entry 5173 (class 0 OID 16652)
-- Dependencies: 220
-- Data for Name: users; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.users (user_id, full_name, email, password_hash, role, phone, created_at) FROM stdin;
1	John Client	john@email.com	$2b$12$ExampleHashedPasswordForDemo123456789	CLIENT	\N	2026-04-25 15:09:25.729144
4	Mike Contractor	mike@email.com	$2b$12$ExampleHashedPasswordForDemo987654321	CONTRACTOR	\N	2026-04-25 15:18:41.556529
5	Sarah Representative	sarah@email.com	$2b$12$ExampleHashedPasswordForDemo555555555	REPRESENTATIVE	\N	2026-04-25 15:18:41.556529
3	John Client	john1@email.com	$2b$12$ExampleHashedPasswordForDemo111111111	CLIENT	\N	2026-04-25 15:18:41.556529
\.


--
-- TOC entry 5204 (class 0 OID 0)
-- Dependencies: 236
-- Name: audit_logs_audit_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.audit_logs_audit_id_seq', 1, true);


--
-- TOC entry 5205 (class 0 OID 0)
-- Dependencies: 226
-- Name: bids_bid_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.bids_bid_id_seq', 1, true);


--
-- TOC entry 5206 (class 0 OID 0)
-- Dependencies: 230
-- Name: contracts_contract_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.contracts_contract_id_seq', 1, true);


--
-- TOC entry 5207 (class 0 OID 0)
-- Dependencies: 232
-- Name: payments_payment_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.payments_payment_id_seq', 1, true);


--
-- TOC entry 5208 (class 0 OID 0)
-- Dependencies: 228
-- Name: projects_project_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.projects_project_id_seq', 1, true);


--
-- TOC entry 5209 (class 0 OID 0)
-- Dependencies: 234
-- Name: reviews_review_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.reviews_review_id_seq', 1, true);


--
-- TOC entry 5210 (class 0 OID 0)
-- Dependencies: 224
-- Name: service_requests_request_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.service_requests_request_id_seq', 1, true);


--
-- TOC entry 5211 (class 0 OID 0)
-- Dependencies: 219
-- Name: users_user_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.users_user_id_seq', 5, true);


--
-- TOC entry 4997 (class 2606 OID 16878)
-- Name: audit_logs audit_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_pkey PRIMARY KEY (audit_id);


--
-- TOC entry 4971 (class 2606 OID 16743)
-- Name: bids bids_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bids
    ADD CONSTRAINT bids_pkey PRIMARY KEY (bid_id);


--
-- TOC entry 4973 (class 2606 OID 16745)
-- Name: bids bids_request_id_contractor_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bids
    ADD CONSTRAINT bids_request_id_contractor_id_key UNIQUE (request_id, contractor_id);


--
-- TOC entry 4960 (class 2606 OID 16676)
-- Name: client_profiles client_profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.client_profiles
    ADD CONSTRAINT client_profiles_pkey PRIMARY KEY (client_id);


--
-- TOC entry 4962 (class 2606 OID 16689)
-- Name: contractor_profiles contractor_profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.contractor_profiles
    ADD CONSTRAINT contractor_profiles_pkey PRIMARY KEY (contractor_id);


--
-- TOC entry 4984 (class 2606 OID 16811)
-- Name: contracts contracts_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.contracts
    ADD CONSTRAINT contracts_pkey PRIMARY KEY (contract_id);


--
-- TOC entry 4986 (class 2606 OID 16813)
-- Name: contracts contracts_project_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.contracts
    ADD CONSTRAINT contracts_project_id_key UNIQUE (project_id);


--
-- TOC entry 4990 (class 2606 OID 16829)
-- Name: payments payments_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_pkey PRIMARY KEY (payment_id);


--
-- TOC entry 4978 (class 2606 OID 16778)
-- Name: projects projects_accepted_bid_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.projects
    ADD CONSTRAINT projects_accepted_bid_id_key UNIQUE (accepted_bid_id);


--
-- TOC entry 4980 (class 2606 OID 16774)
-- Name: projects projects_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.projects
    ADD CONSTRAINT projects_pkey PRIMARY KEY (project_id);


--
-- TOC entry 4982 (class 2606 OID 16776)
-- Name: projects projects_request_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.projects
    ADD CONSTRAINT projects_request_id_key UNIQUE (request_id);


--
-- TOC entry 4964 (class 2606 OID 16700)
-- Name: representative_profiles representative_profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.representative_profiles
    ADD CONSTRAINT representative_profiles_pkey PRIMARY KEY (representative_id);


--
-- TOC entry 4993 (class 2606 OID 16849)
-- Name: reviews reviews_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.reviews
    ADD CONSTRAINT reviews_pkey PRIMARY KEY (review_id);


--
-- TOC entry 4995 (class 2606 OID 16851)
-- Name: reviews reviews_project_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.reviews
    ADD CONSTRAINT reviews_project_id_key UNIQUE (project_id);


--
-- TOC entry 4969 (class 2606 OID 16723)
-- Name: service_requests service_requests_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.service_requests
    ADD CONSTRAINT service_requests_pkey PRIMARY KEY (request_id);


--
-- TOC entry 4956 (class 2606 OID 16667)
-- Name: users users_email_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_email_key UNIQUE (email);


--
-- TOC entry 4958 (class 2606 OID 16665)
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (user_id);


--
-- TOC entry 4974 (class 1259 OID 16892)
-- Name: idx_bids_contractor_id; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_bids_contractor_id ON public.bids USING btree (contractor_id);


--
-- TOC entry 4975 (class 1259 OID 16891)
-- Name: idx_bids_request_id; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_bids_request_id ON public.bids USING btree (request_id);


--
-- TOC entry 4987 (class 1259 OID 16894)
-- Name: idx_payments_project_id; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_payments_project_id ON public.payments USING btree (project_id);


--
-- TOC entry 4988 (class 1259 OID 16919)
-- Name: idx_payments_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_payments_status ON public.payments USING btree (payment_status);


--
-- TOC entry 4976 (class 1259 OID 16893)
-- Name: idx_projects_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_projects_status ON public.projects USING btree (status);


--
-- TOC entry 4991 (class 1259 OID 16895)
-- Name: idx_reviews_contractor_id; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_reviews_contractor_id ON public.reviews USING btree (contractor_id);


--
-- TOC entry 4965 (class 1259 OID 16890)
-- Name: idx_service_requests_location; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_service_requests_location ON public.service_requests USING btree (location);


--
-- TOC entry 4966 (class 1259 OID 16888)
-- Name: idx_service_requests_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_service_requests_status ON public.service_requests USING btree (status);


--
-- TOC entry 4967 (class 1259 OID 16889)
-- Name: idx_service_requests_type; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_service_requests_type ON public.service_requests USING btree (service_type);


--
-- TOC entry 5021 (class 2620 OID 16916)
-- Name: contracts trg_audit_contracts; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_contracts AFTER INSERT OR DELETE OR UPDATE ON public.contracts FOR EACH ROW EXECUTE FUNCTION public.audit_table_changes();


--
-- TOC entry 5022 (class 2620 OID 16915)
-- Name: payments trg_audit_payments; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_payments AFTER INSERT OR DELETE OR UPDATE ON public.payments FOR EACH ROW EXECUTE FUNCTION public.audit_table_changes();


--
-- TOC entry 5019 (class 2620 OID 16914)
-- Name: projects trg_audit_projects; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_projects AFTER INSERT OR DELETE OR UPDATE ON public.projects FOR EACH ROW EXECUTE FUNCTION public.audit_table_changes();


--
-- TOC entry 5018 (class 2620 OID 16885)
-- Name: bids trg_create_project_after_bid_acceptance; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_create_project_after_bid_acceptance AFTER UPDATE ON public.bids FOR EACH ROW EXECUTE FUNCTION public.create_project_after_bid_acceptance();


--
-- TOC entry 5020 (class 2620 OID 16913)
-- Name: projects trg_update_completed_projects; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_update_completed_projects AFTER UPDATE OF status ON public.projects FOR EACH ROW EXECUTE FUNCTION public.update_completed_projects();


--
-- TOC entry 5023 (class 2620 OID 16887)
-- Name: reviews trg_update_contractor_rating; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_update_contractor_rating AFTER INSERT OR UPDATE ON public.reviews FOR EACH ROW EXECUTE FUNCTION public.update_contractor_rating();


--
-- TOC entry 5015 (class 2620 OID 16903)
-- Name: client_profiles trg_validate_client_role; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_validate_client_role BEFORE INSERT OR UPDATE ON public.client_profiles FOR EACH ROW EXECUTE FUNCTION public.validate_user_role();


--
-- TOC entry 5016 (class 2620 OID 16905)
-- Name: contractor_profiles trg_validate_contractor_role; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_validate_contractor_role BEFORE INSERT OR UPDATE ON public.contractor_profiles FOR EACH ROW EXECUTE FUNCTION public.validate_contractor_role();


--
-- TOC entry 5017 (class 2620 OID 16907)
-- Name: representative_profiles trg_validate_representative_role; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_validate_representative_role BEFORE INSERT OR UPDATE ON public.representative_profiles FOR EACH ROW EXECUTE FUNCTION public.validate_representative_role();


--
-- TOC entry 5024 (class 2620 OID 16918)
-- Name: reviews trg_validate_review_project_completed; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_validate_review_project_completed BEFORE INSERT OR UPDATE ON public.reviews FOR EACH ROW EXECUTE FUNCTION public.validate_review_project_completed();


--
-- TOC entry 5014 (class 2606 OID 16879)
-- Name: audit_logs audit_logs_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- TOC entry 5002 (class 2606 OID 16751)
-- Name: bids bids_contractor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bids
    ADD CONSTRAINT bids_contractor_id_fkey FOREIGN KEY (contractor_id) REFERENCES public.contractor_profiles(contractor_id);


--
-- TOC entry 5003 (class 2606 OID 16756)
-- Name: bids bids_representative_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bids
    ADD CONSTRAINT bids_representative_id_fkey FOREIGN KEY (representative_id) REFERENCES public.representative_profiles(representative_id);


--
-- TOC entry 5004 (class 2606 OID 16746)
-- Name: bids bids_request_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bids
    ADD CONSTRAINT bids_request_id_fkey FOREIGN KEY (request_id) REFERENCES public.service_requests(request_id) ON DELETE CASCADE;


--
-- TOC entry 4998 (class 2606 OID 16677)
-- Name: client_profiles client_profiles_client_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.client_profiles
    ADD CONSTRAINT client_profiles_client_id_fkey FOREIGN KEY (client_id) REFERENCES public.users(user_id) ON DELETE CASCADE;


--
-- TOC entry 4999 (class 2606 OID 16690)
-- Name: contractor_profiles contractor_profiles_contractor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.contractor_profiles
    ADD CONSTRAINT contractor_profiles_contractor_id_fkey FOREIGN KEY (contractor_id) REFERENCES public.users(user_id) ON DELETE CASCADE;


--
-- TOC entry 5009 (class 2606 OID 16814)
-- Name: contracts contracts_project_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.contracts
    ADD CONSTRAINT contracts_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects(project_id) ON DELETE CASCADE;


--
-- TOC entry 5010 (class 2606 OID 16830)
-- Name: payments payments_project_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects(project_id) ON DELETE CASCADE;


--
-- TOC entry 5005 (class 2606 OID 16784)
-- Name: projects projects_accepted_bid_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.projects
    ADD CONSTRAINT projects_accepted_bid_id_fkey FOREIGN KEY (accepted_bid_id) REFERENCES public.bids(bid_id);


--
-- TOC entry 5006 (class 2606 OID 16789)
-- Name: projects projects_client_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.projects
    ADD CONSTRAINT projects_client_id_fkey FOREIGN KEY (client_id) REFERENCES public.client_profiles(client_id);


--
-- TOC entry 5007 (class 2606 OID 16794)
-- Name: projects projects_contractor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.projects
    ADD CONSTRAINT projects_contractor_id_fkey FOREIGN KEY (contractor_id) REFERENCES public.contractor_profiles(contractor_id);


--
-- TOC entry 5008 (class 2606 OID 16779)
-- Name: projects projects_request_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.projects
    ADD CONSTRAINT projects_request_id_fkey FOREIGN KEY (request_id) REFERENCES public.service_requests(request_id);


--
-- TOC entry 5000 (class 2606 OID 16701)
-- Name: representative_profiles representative_profiles_representative_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.representative_profiles
    ADD CONSTRAINT representative_profiles_representative_id_fkey FOREIGN KEY (representative_id) REFERENCES public.users(user_id) ON DELETE CASCADE;


--
-- TOC entry 5011 (class 2606 OID 16857)
-- Name: reviews reviews_client_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.reviews
    ADD CONSTRAINT reviews_client_id_fkey FOREIGN KEY (client_id) REFERENCES public.client_profiles(client_id);


--
-- TOC entry 5012 (class 2606 OID 16862)
-- Name: reviews reviews_contractor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.reviews
    ADD CONSTRAINT reviews_contractor_id_fkey FOREIGN KEY (contractor_id) REFERENCES public.contractor_profiles(contractor_id);


--
-- TOC entry 5013 (class 2606 OID 16852)
-- Name: reviews reviews_project_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.reviews
    ADD CONSTRAINT reviews_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects(project_id) ON DELETE CASCADE;


--
-- TOC entry 5001 (class 2606 OID 16724)
-- Name: service_requests service_requests_client_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.service_requests
    ADD CONSTRAINT service_requests_client_id_fkey FOREIGN KEY (client_id) REFERENCES public.client_profiles(client_id);


-- Completed on 2026-04-25 17:05:23

--
-- PostgreSQL database dump complete
--

\unrestrict R217rmJ5eN3tzEFmIxQWowRy31do9cXAMf0oMHUfACxs5ZEUKPrmCSRL6VPqQvP


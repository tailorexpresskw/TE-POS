CREATE TABLE `customer_addresses` (
	`id` text PRIMARY KEY NOT NULL,
	`customer_id` text NOT NULL,
	`label` text NOT NULL,
	`address` text NOT NULL,
	FOREIGN KEY (`customer_id`) REFERENCES `customers`(`id`) ON UPDATE no action ON DELETE no action
);
--> statement-breakpoint
CREATE INDEX `customer_addresses_customer` ON `customer_addresses` (`customer_id`);--> statement-breakpoint
CREATE TABLE `customer_portal_links` (
	`customer_id` text PRIMARY KEY NOT NULL,
	`token_hash` text NOT NULL,
	`expires_at` text NOT NULL,
	FOREIGN KEY (`customer_id`) REFERENCES `customers`(`id`) ON UPDATE no action ON DELETE no action
);
--> statement-breakpoint
CREATE UNIQUE INDEX `customer_portal_links_token_hash_unique` ON `customer_portal_links` (`token_hash`);--> statement-breakpoint
CREATE TABLE `discount_codes` (
	`id` text PRIMARY KEY NOT NULL,
	`name` text NOT NULL,
	`sponsor` text DEFAULT '' NOT NULL,
	`percent` integer NOT NULL,
	`active` integer DEFAULT 1 NOT NULL,
	CONSTRAINT "discount_codes_percent_range" CHECK("discount_codes"."percent" BETWEEN 1 AND 100),
	CONSTRAINT "discount_codes_active_values" CHECK("discount_codes"."active" IN (0,1))
);
--> statement-breakpoint
CREATE TABLE `member_preferences` (
	`member_id` text PRIMARY KEY NOT NULL,
	`theme` text NOT NULL,
	FOREIGN KEY (`member_id`) REFERENCES `members`(`id`) ON UPDATE no action ON DELETE no action,
	CONSTRAINT "member_preferences_theme_values" CHECK("member_preferences"."theme" IN ('system','light','dark'))
);
--> statement-breakpoint
CREATE INDEX `audit_created_at` ON `audit` (`created_at`);
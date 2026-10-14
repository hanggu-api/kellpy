import { z } from "zod";

const addressSchema = z.object({
  region_code: z.string().min(1),
  city: z.string().min(1),
  postal_code: z.string().min(1),
  street: z.string().min(1),
  number: z.string().min(1),
  complement: z.string().optional(),
  locality: z.string().min(1),
  country: z.string().length(3).default("BRA"),
});

const phoneSchema = z.object({
  area: z.string().min(1),
  country: z.string().min(1).default("55"),
  number: z.string().min(1),
});

const personSchema = z.object({
  birth_date: z.string().date(),
  name: z.string().min(1),
  tax_id: z.string().regex(/^\d{11}$/, "CPF deve conter 11 dígitos"),
  mother_name: z.string().min(1),
  address: addressSchema.optional(),
  phones: z.array(phoneSchema).optional(),
});

const companySchema = z.object({
  name: z.string().min(1),
  tax_id: z.string().regex(/^\d{14}$/, "CNPJ deve conter 14 dígitos"),
  trade_name: z.string().optional(),
  address: addressSchema.optional(),
  phones: z.array(phoneSchema).optional(),
});

export const pagBankAccountInputSchema = z
  .object({
    type: z.enum(["BUYER", "SELLER"]),
    email: z.string().email(),
    person: personSchema,
    business_category: z.string().min(1).optional(),
    company: companySchema.optional(),
    tos_acceptance: z.object({
      user_ip: z.string().ip(),
      date: z.string().datetime({ offset: true }),
    }),
  })
  .strict()
  .superRefine((account, context) => {
    if (account.type === "SELLER" && !account.business_category) {
      context.addIssue({
        code: z.ZodIssueCode.custom,
        path: ["business_category"],
        message: "business_category é obrigatório para SELLER",
      });
    }
  });

export type PagBankAccountInput = z.infer<typeof pagBankAccountInputSchema>;

export type PagBankAccountResponse = {
  id?: string;
  created_at?: string;
  type?: "BUYER" | "SELLER";
  email?: string;
  token?: {
    token_type?: string;
    access_token?: string;
    refresh_token?: string;
    expires_in?: number;
    scope?: string;
  };
};
